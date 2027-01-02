/* Bounded JSON, UTC timestamps, fixed-point tariffs and settlement.
 * No networking, filesystem writes, external libraries or timezone dependency. */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <inttypes.h>
#include <string.h>
#include <ctype.h>

#define LIMIT 262144
#define TOKENS 16000
#define MAX_POINTS 1024
#define MISSING INT32_MAX
#define MIN_EPOCH INT64_C(1577836800)
#define MAX_EPOCH INT64_C(2147483647)
static char json[LIMIT+1];
static size_t pos, len;
struct token { size_t a,b; int end, children; char type; };
static struct token tok[TOKENS];
static int nt;
struct point { int64_t t; int32_t value; };
struct price { int64_t t; int32_t total, energy, tax, export_price; };
static struct price prices[MAX_POINTS];
static size_t np;
static struct point archives[6][MAX_POINTS];
static int counts[6];

static void ws(void) {
    while (pos<len && strchr(" \t\r\n",json[pos])) pos++;
}
static int digit(char c) { return c>='0' && c<='9'; }
static int string(void) {
    if (json[pos++]!='"') return 0;
    while (pos<len) {
        unsigned char c=(unsigned char)json[pos++];
        if (c=='"') return 1;
        if (c<32) return 0;
        if (c=='\\') {
            if (pos>=len) return 0;
            c=(unsigned char)json[pos++];
            if (c=='u') {
                for (int i=0;i<4;i++)
                    if (pos>=len || !isxdigit((unsigned char)json[pos++])) return 0;
            } else if (!strchr("\"\\/bfnrt",c)) return 0;
        }
    }
    return 0;
}
static int num(void) {
    if (json[pos]=='-') pos++;
    if (json[pos]=='0') pos++;
    else {
        if (json[pos]<'1' || json[pos]>'9') return 0;
        do { pos++; } while (digit(json[pos]));
    }
    if (json[pos]=='.') {
        pos++;
        if (!digit(json[pos])) return 0;
        while (digit(json[pos])) pos++;
    }
    if (json[pos]=='e' || json[pos]=='E') {
        pos++;
        if (json[pos]=='+' || json[pos]=='-') pos++;
        if (!digit(json[pos])) return 0;
        while (digit(json[pos])) pos++;
    }
    return 1;
}
static int eq(int i, const char *s) {
    return i>=0 && tok[i].type=='"' && tok[i].b-tok[i].a==strlen(s)+2 &&
        !memcmp(json+tok[i].a+1,s,strlen(s));
}
static int samekey(int a,int b) {
    return tok[a].b-tok[a].a==tok[b].b-tok[b].a &&
        !memcmp(json+tok[a].a,json+tok[b].a,tok[a].b-tok[a].a);
}
static int parse(int depth) {
    ws();
    if (pos>=len || nt>=TOKENS || depth>24) return -1;
    int i=nt++;
    tok[i]=(struct token){pos,0,0,0,json[pos]};
    char c=json[pos];
    if (c=='{' || c=='[') {
        char close=c=='{'?'}':']';
        pos++; ws();
        if (json[pos]!=close) {
            for (;;) {
                if (c=='{') {
                    if (json[pos]!='"') return -1;
                    int key=parse(depth+1);
                    if (key<0) return -1;
                    /* Escaped property names are not used by these APIs.
                       Reject rather than let aliases bypass duplicate checks. */
                    if (memchr(json+tok[key].a+1,'\\',tok[key].b-tok[key].a-2)) return -1;
                    for (int k=i+1;k<key;k=tok[k+1].end)
                        if (samekey(k,key)) return -1;
                    ws(); if (json[pos++]!=':') return -1;
                }
                if (parse(depth+1)<0) return -1;
                tok[i].children++;
                ws();
                if (json[pos]==close) break;
                if (json[pos++]!=',') return -1;
                ws();
            }
        }
        pos++;
    } else if (c=='"') {
        if (!string()) return -1;
    } else if (c=='n' || c=='t' || c=='f') {
        const char *lit=c=='n'?"null":c=='t'?"true":"false";
        size_t n=strlen(lit);
        if (len-pos<n || memcmp(json+pos,lit,n)) return -1;
        pos+=n;
    } else if (!num()) return -1;
    else tok[i].type='d';
    tok[i].b=pos; tok[i].end=nt;
    return i;
}
static int load(const char *file) {
    FILE *f=fopen(file,"rb");
    if (!f) return 0;
    len=fread(json,1,LIMIT+1,f);
    int ok=!ferror(f) && len<=LIMIT && !memchr(json,0,len);
    fclose(f);
    if (!ok) return 0;
    json[len]=0; pos=0; nt=0;
    if (parse(0)!=0) return 0;
    ws(); return pos==len;
}
static int field(int i,const char *s) {
    if (i<0 || tok[i].type!='{') return -1;
    for (int k=i+1;k<tok[i].end;k=tok[k+1].end)
        if (eq(k,s)) return k+1;
    return -1;
}
static int type(int i,char c) { return i>=0 && tok[i].type==c; }
static int ndigits(const char *s,int n) {
    int v=0;
    for(int i=0;i<n;i++) { if(!digit(s[i])) return -1; v=v*10+s[i]-'0'; }
    return v;
}
static int leap(int y) { return y%4==0 && (y%100!=0 || y%400==0); }
static int monthdays(int y,int m) {
    static const int days[]={31,28,31,30,31,30,31,31,30,31,30,31};
    return days[m-1]+(m==2 && leap(y));
}
static int64_t timestamp(int i) {
    if (!type(i,'"')) return -1;
    size_t n=tok[i].b-tok[i].a-2;
    const char *s=json+tok[i].a+1;
    if (n<20 || n>35) return -1;
    if(s[4]!='-' || s[7]!='-' || s[10]!='T' || s[13]!=':' || s[16]!=':') return -1;
    int y=ndigits(s,4), m=ndigits(s+5,2), d=ndigits(s+8,2);
    int h=ndigits(s+11,2), min=ndigits(s+14,2), sec=ndigits(s+17,2);
    if(y<2020 || y>2038 || m<1 || m>12 || d<1 || d>monthdays(y,m) ||
       h<0 || h>23 || min<0 || min>59 || sec!=0) return -1;
    size_t z=19;
    if(s[z]=='.') {
        z++;
        size_t first=z;
        while(z<n && s[z]=='0') z++;
        if(z==first) return -1;
    }
    int offset=0;
    if(n-z==1) { if(s[z]!='Z') return -1; }
    else {
        if(z>n || n-z!=6) return -1;
        int oh=ndigits(s+z+1,2), om=ndigits(s+z+4,2);
        if ((s[z]!='+' && s[z]!='-') || s[z+3]!=':' || oh<0 || oh>14 ||
            om<0 || om>59 || (oh==14 && om)) return -1;
        offset=(oh*60+om)*60*(s[z]=='-'?-1:1);
    }
    int64_t days=0;
    for(int year=1970;year<y;year++) days+=365+leap(year);
    for(int month=1;month<m;month++) days+=monthdays(y,month);
    int64_t t=(days+d-1)*86400+h*3600+min*60-offset;
    return t>=MIN_EPOCH && t<MAX_EPOCH && t%900==0?t:-1;
}
/* Convert decimal JSON number to microEUR exactly, ties away from zero.
   Bound exponent/length and reserve signed INT32_MAX for missing. */
static int scale(int i,int32_t *out) {
    if (!type(i,'d')) return 0;
    const char *s=json+tok[i].a,*end=json+tok[i].b;
    int negative=*s=='-', decimal=-1, n=0, exp=0;
    char digits[80];
    if (negative) s++;
    for(;s<end && *s!='e' && *s!='E';s++) {
        if (*s=='.') decimal=n;
        else { if(n==(int)sizeof digits) return 0; digits[n++]=*s; }
    }
    if(decimal<0) decimal=n;
    if(s<end) {
        s++; int eneg=*s=='-';
        if(*s=='+' || *s=='-') s++;
        for(;s<end;s++) { if(exp>1000) return 0; exp=exp*10+*s-'0'; }
        if(eneg) exp=-exp;
    }
    int cut=decimal+exp+6;
    int64_t v=0;
    if(cut>n+12) {
        for(int k=0;k<n;k++) if(digits[k]!='0') return 0;
        *out=0; return 1;
    }
    for(int k=0;k<cut;k++) {
        v=v*10+(k<n?digits[k]-'0':0);
        if(v>=INT32_MAX) return 0;
    }
    if(cut>=0 && cut<n && digits[cut]>='5') v++;
    if(v>=INT32_MAX) return 0;
    *out=(int32_t)(negative?-v:v);
    return 1;
}
static int intspan(const char *s,size_t n,int64_t *out) {
    if(!n) return 0;
    int neg=*s=='-'; if(neg) { s++; n--; }
    if(!n || (n>1 && *s=='0')) return 0;
    int64_t v=0;
    for(size_t k=0;k<n;k++) {
        if(!digit(s[k]) || v>(INT64_MAX-(s[k]-'0'))/10) return 0;
        v=v*10+s[k]-'0';
    }
    *out=neg?-v:v; return 1;
}
static int arg(const char *s,int64_t *v) { return intspan(s,strlen(s),v); }
static int pricearray(int a,int adjusted,int64_t adjustment) {
    if(!type(a,'[')) return 0;
    for(int i=a+1;i<tok[a].end;i=tok[i].end) {
        if(np==MAX_POINTS || !type(i,'{')) return 0;
        struct price p;
        p.t=timestamp(field(i,"startsAt"));
        if(p.t<0 || !eq(field(i,"currency"),"EUR") ||
           !scale(field(i,"total"),&p.total) || !scale(field(i,"energy"),&p.energy) ||
           !scale(field(i,"tax"),&p.tax)) return 0;
        p.export_price=MISSING;
        if(adjusted) {
            int64_t v=(int64_t)p.energy+adjustment;
            if(v<=-INT32_MAX || v>=INT32_MAX) return 0;
            p.export_price=(int32_t)v;
        }
        prices[np++]=p;
    }
    return 1;
}
static int priceorder(const void *a,const void *b) {
    int64_t x=((const struct price *)a)->t,y=((const struct price *)b)->t;
    return (x>y)-(x<y);
}
static int pricefile(const char *file,int historical,int adjusted,int64_t adj) {
    if(!load(file) || !type(0,'{') || field(0,"errors")>=0) return 0;
    int homes=field(field(field(0,"data"),"viewer"),"homes");
    if(!type(homes,'[') || tok[homes].children!=1) return 0;
    int sub=field(homes+1,"currentSubscription");
    if(historical) {
        if(!pricearray(field(field(sub,"priceInfoRange"),"nodes"),adjusted,adj)) return 0;
    } else {
        int pi=field(sub,"priceInfo");
        if(!pricearray(field(pi,"today"),adjusted,adj) ||
           !pricearray(field(pi,"tomorrow"),adjusted,adj)) return 0;
    }
    qsort(prices,np,sizeof prices[0],priceorder);
    for(size_t k=1;k<np;k++) if(prices[k].t==prices[k-1].t) return 0;
    puts("start_epoch,import_price,spot_price,tax,export_price");
    for(size_t k=0;k<np;k++) {
        struct price p=prices[k];
        printf("%" PRId64 ",%" PRId32 ",%" PRId32 ",%" PRId32 ",",p.t,p.total,p.energy,p.tax);
        if(p.export_price!=MISSING) printf("%" PRId32,p.export_price);
        putchar('\n');
    }
    return !ferror(stdout);
}
static int pointorder(const void*a,const void*b) {
    int64_t x=((const struct point*)a)->t,y=((const struct point*)b)->t;
    return (x>y)-(x<y);
}
static int rrd(const char *file,int a) {
    if(!load(file) || !type(0,'{') || tok[0].children==0 ||
       tok[0].children>MAX_POINTS) return 0;
    int n=0;
    for(int k=1;k<tok[0].end;k=tok[k+1].end) {
        int64_t t,v;
        if(!intspan(json+tok[k].a+1,tok[k].b-tok[k].a-2,&t) ||
           t<MIN_EPOCH || t>=MAX_EPOCH || t%900) return 0;
        if(type(k+1,'n')) v=MISSING;
        else if(!type(k+1,'d') || !intspan(json+tok[k+1].a,tok[k+1].b-tok[k+1].a,&v) ||
                v<INT32_MIN || v>INT32_MAX) return 0;
        archives[a][n++]=(struct point){t,(int32_t)v};
    }
    qsort(archives[a],(size_t)n,sizeof(struct point),pointorder);
    for(int k=1;k<n;k++) if(archives[a][k].t==archives[a][k-1].t) return 0;
    counts[a]=n; return 1;
}
static void cell(int32_t v) { if(v!=MISSING) printf("%" PRId32,v); }
static int32_t settle(int32_t wh,int32_t price) {
    if(wh<0 || wh==MISSING || price==MISSING) return MISSING;
    int64_t product=(int64_t)wh*price;
    int64_t result=(product+(product<0?-500:500))/1000;
    return result<INT32_MIN || result>=MISSING?MISSING:(int32_t)result;
}
/* Snapshot calendar: Netherlands CET/CEST, EU last-Sunday rule.
 * Deliberately independent of the thermostat's GMT clock / installed tzdata.
 * These rules are limited to the supported 2020..2037 epoch range. */
static int64_t daynum(int y,int m,int d) {
    int64_t days=0;
    for(int year=1970;year<y;year++) days+=365+leap(year);
    for(int month=1;month<m;month++) days+=monthdays(y,month);
    return days+d-1;
}
static void civil(int64_t days,int *y,int *m,int *d) {
    *y=1970; *m=1;
    while(days>=365+leap(*y)) { days-=365+leap(*y); ++*y; }
    while(days>=monthdays(*y,*m)) { days-=monthdays(*y,*m); ++*m; }
    *d=(int)days+1;
}
static int64_t transition(int y,int m) {
    int64_t last=daynum(y,m,monthdays(y,m));
    return (last-(last+4)%7)*86400+3600;
}
static int offset_minutes(int64_t t) {
    int y,m,d;
    civil(t/86400,&y,&m,&d);
    return t>=transition(y,3) && t<transition(y,10)?120:60;
}
static int64_t midnight(int64_t localday) {
    /* At midnight on either transition day, offset is the pre-transition one. */
    int64_t nominal=localday*86400;
    return nominal-offset_minutes(nominal-7200)*60;
}
struct window {
    int64_t localday,start,completed,price_end;
    int days;
};
static int snapshot_window(const char *now_arg,const char *days_arg,int64_t *now,struct window *w) {
    int64_t past;
    if(!arg(now_arg,now) || !arg(days_arg,&past) || past<0 || past>7 ||
       *now<MIN_EPOCH || *now>=INT64_C(2147300000)) return 0;
    w->localday=(*now+offset_minutes(*now)*60)/86400-past;
    w->days=(int)past+2;
    w->start=midnight(w->localday);
    w->completed=((*now-120)/900)*900-900;
    w->price_end=midnight(w->localday+w->days)-900;
    if(w->start-900<MIN_EPOCH || w->price_end>=MAX_EPOCH ||
       w->price_end< w->start || (w->price_end-w->start)/900+1>MAX_POINTS ||
       w->price_end>(*now/900)*900+199*900) return 0;
    return 1;
}
static int snapshot_archive(const char *path,int a,int64_t start,int64_t end) {
    if(end<start) return !strcmp(path,"-");
    if(!rrd(path,a) || counts[a]!=(end-start)/900+1) return 0;
    for(int k=0;k<counts[a];k++) {
        if(archives[a][k].t!=start+(int64_t)k*900) return 0;
        if(a<2 && archives[a][k].value<0) return 0;
    }
    return 1;
}
static void jsoncell(int32_t value) {
    if(value==MISSING) fputs("null",stdout);
    else cell(value);
}
static int snapshot(int64_t now,const struct window *w,char **paths) {
    for(int a=0;a<6;a++) {
        int64_t end=(a==2 || a==3)?w->price_end:w->completed;
        if(!snapshot_archive(paths[a],a,w->start,end)) {
            fprintf(stderr,"Snapshot archive %d rejected (invalid data or unexpected range)\n",a+1);
            return 0;
        }
    }
    printf("{\"version\":1,\"mode\":\"live\",\"generatedAt\":%" PRId64 ",\"days\":[",now);
    for(int day=0;day<w->days;day++) {
        int y,m,d;
        civil(w->localday+day,&y,&m,&d);
        int64_t first=midnight(w->localday+day), next=midnight(w->localday+day+1);
        printf("%s{\"date\":\"%04d-%02d-%02d\",\"start\":%" PRId64 ",\"slots\":[",day?",":"",y,m,d,first);
        for(int64_t t=first;t<next;t+=900) {
            int k=(int)((t-w->start)/900);
            int32_t v[6];
            for(int a=0;a<6;a++) v[a]=k<counts[a]?archives[a][k].value:MISSING;
            /* Reads across archives are not transactional: mask stale financial
             * samples, don't calculate replacements or modify archived data. */
            if(v[4]!=settle(v[0],v[2])) v[4]=MISSING;
            if(v[5]!=settle(v[1],v[3])) v[5]=MISSING;
            printf("%s[%d",t==first?"":",",offset_minutes(t));
            for(int a=0;a<6;a++) { putchar(','); jsoncell(v[a]); }
            putchar(']');
        }
        fputs("]}",stdout);
    }
    puts("]}");
    return !ferror(stdout);
}
/* Year-to-date rollup in bounded seven-day chunks, split at Amsterdam
 * month boundaries. A separate RAM view, never another persistent archive. */
#define CHUNK_POINTS 672
struct summary_month { int64_t start,end,sum[4],count[4]; };
struct summary { int year,n; int64_t now,through; struct summary_month month[12]; };
static int summary_init(const char *now_arg,struct summary *s) {
    if(!arg(now_arg,&s->now) || s->now<MIN_EPOCH || s->now>=INT64_C(2147300000)) return 0;
    int m,d;
    civil((s->now+offset_minutes(s->now)*60)/86400,&s->year,&m,&d);
    s->n=m;
    int64_t first=midnight(daynum(s->year,1,1));
    if(first-900<MIN_EPOCH) return 0;
    s->through=((s->now-120)/900)*900;
    if(s->through<first) s->through=first;
    for(int i=0;i<m;i++) {
        struct summary_month *a=&s->month[i];
        a->start=midnight(daynum(s->year,i+1,1));
        a->end=i+1==m?s->through:midnight(daynum(s->year,i+2,1));
        if(a->end>s->through) a->end=s->through;
        /* First minutes of a new month: no completed quarter yet in it. */
        if(a->end<a->start) a->end=a->start;
    }
    return 1;
}
static int64_t chunk_end(int64_t start,int64_t end) {
    int64_t next=start+CHUNK_POINTS*900;
    return next<end?next:end;
}
static int summary_plan(const struct summary *s) {
    for(int m=0;m<s->n;m++) {
        const struct summary_month *a=&s->month[m];
        for(int64_t t=a->start;t<a->end;t=chunk_end(t,a->end))
            printf("%" PRId64 " %" PRId64 "\n",t,chunk_end(t,a->end)-900);
    }
    return !ferror(stdout);
}
static int summary_chunk(const char *from,const char *to,char **paths) {
    int64_t start,end;
    if(!arg(from,&start) || !arg(to,&end) || start<MIN_EPOCH || end>=MAX_EPOCH ||
       start%900 || end%900 || end<start || (end-start)/900>=CHUNK_POINTS) return 0;
    for(int a=0;a<6;a++) if(!snapshot_archive(paths[a],a,start,end)) return 0;
    int64_t sum[4]={0},count[4]={0};
    for(int k=0;k<counts[0];k++) {
        int32_t v[6];
        for(int a=0;a<6;a++) v[a]=archives[a][k].value;
        if(v[4]!=settle(v[0],v[2])) v[4]=MISSING;
        if(v[5]!=settle(v[1],v[3])) v[5]=MISSING;
        int32_t cells[4]={v[0],v[1],v[4],v[5]};
        for(int a=0;a<4;a++) if(cells[a]!=MISSING) { sum[a]+=cells[a]; count[a]++; }
    }
    printf("%" PRId64 " %" PRId64,start,end);
    for(int i=0;i<4;i++) printf(" %" PRId64 " %" PRId64,count[i],sum[i]);
    putchar('\n');
    return !ferror(stdout);
}
static int summary_row(FILE *f,int64_t start,int64_t end,struct summary_month *a) {
    char line[512];
    int64_t v[10];
    if(!fgets(line,sizeof line,f) || !strchr(line,'\n')) return 0;
    char *p=strtok(line," \n");
    for(int i=0;i<10;i++) {
        if(!p || !arg(p,&v[i])) return 0;
        p=strtok(NULL," \n");
    }
    if(p || v[0]!=start || v[1]!=end) return 0;
    int64_t n=(end-start)/900+1;
    for(int i=0;i<4;i++) {
        int64_t count=v[2+i*2], sum=v[3+i*2];
        if(count<0 || count>n || sum>count*(INT64_C(2147483646)) ||
           sum<(i<2?0:-count*INT64_C(2147483648))) return 0;
        a->count[i]+=count; a->sum[i]+=sum;
    }
    return 1;
}
static int summary_json(struct summary *s,const char *path) {
    FILE *f=fopen(path,"r");
    if(!f) return 0;
    int ok=1;
    for(int m=0;m<s->n && ok;m++) {
        struct summary_month *a=&s->month[m];
        for(int64_t t=a->start;t<a->end;t=chunk_end(t,a->end))
            if(!summary_row(f,t,chunk_end(t,a->end)-900,a)) { ok=0; break; }
    }
    if(fgetc(f)!=EOF || ferror(f)) ok=0;
    fclose(f);
    if(!ok) return 0;
    printf("{\"version\":1,\"generatedAt\":%" PRId64 ",\"year\":%d,\"through\":%" PRId64 ",\"offset\":%d,\"months\":[",
           s->now,s->year,s->through,offset_minutes(s->through));
    for(int m=0;m<s->n;m++) {
        struct summary_month *a=&s->month[m];
        printf("%s{\"month\":%d,\"expected\":%" PRId64 ",\"metrics\":[",m?",":"",m+1,(a->end-a->start)/900);
        for(int i=0;i<4;i++) {
            printf("%s[%" PRId64 ",",i?",":"",a->count[i]);
            if(a->count[i]) printf("%" PRId64,a->sum[i]); else fputs("null",stdout);
            putchar(']');
        }
        fputs("]}",stdout);
    }
    puts("]}");
    return !ferror(stdout);
}
int main(int argc,char **argv) {
    int64_t adjustment=0;
    if((argc==3 && !strcmp(argv[1],"--summary-plan")) ||
       (argc==4 && !strcmp(argv[1],"--summary-json"))) {
        struct summary s={0};
        if(!summary_init(argv[2],&s)) return 1;
        return (argc==3?summary_plan(&s):summary_json(&s,argv[3]))?0:1;
    }
    if(argc==10 && !strcmp(argv[1],"--summary-chunk"))
        return summary_chunk(argv[2],argv[3],argv+4)?0:1;
    if((argc==4 && !strcmp(argv[1],"--snapshot-range")) ||
       (argc==10 && !strcmp(argv[1],"--snapshot"))) {
        int64_t now;
        struct window w;
        if(!snapshot_window(argv[2],argv[3],&now,&w)) {
            fputs("Invalid snapshot clock or day window\n",stderr); return 1;
        }
        if(argc==4) {
            printf("%" PRId64 " %" PRId64 " %" PRId64 "\n",w.start,w.completed,w.price_end);
            return ferror(stdout)?1:0;
        }
        return snapshot(now,&w,argv+4)?0:1;
    }
    if((argc==3 || argc==4) && (!strcmp(argv[1],"--prices") || !strcmp(argv[1],"--history"))) {
        if(argc==4 && (!arg(argv[3],&adjustment) || adjustment<=-INT32_MAX || adjustment>=INT32_MAX)) return 2;
        if(pricefile(argv[2],!strcmp(argv[1],"--history"),argc==4,adjustment)) return 0;
        fputs("Invalid or ambiguous Tibber price response; no samples accepted\n",stderr); return 1;
    }
    if(argc==3 && !strcmp(argv[1],"--dump")) {
        if(!rrd(argv[2],0)) return 1;
        for(int k=0;k<counts[0];k++) {
            printf("%" PRId64 ",",archives[0][k].t); cell(archives[0][k].value); putchar('\n');
        }
        return ferror(stdout)?1:0;
    }
    if(argc==6 && !strcmp(argv[1],"--settle")) {
        for(int a=0;a<4;a++) if(!rrd(argv[a+2],a)) return 1;
        for(int a=1;a<4;a++) {
            if(counts[a]!=counts[0]) return 1;
            for(int k=0;k<counts[0];k++) if(archives[a][k].t!=archives[0][k].t) return 1;
        }
        puts("start_epoch,import_cost,export_revenue");
        for(int k=0;k<counts[0];k++) {
            printf("%" PRId64 ",",archives[0][k].t);
            cell(settle(archives[0][k].value,archives[2][k].value)); putchar(',');
            cell(settle(archives[1][k].value,archives[3][k].value)); putchar('\n');
        }
        return ferror(stdout)?1:0;
    }
    fputs("Usage: toon-tibber-pricing --prices|--history FILE [EXPORT_ADJUSTMENT_MICROEUR_PER_KWH]\n"
          "       toon-tibber-pricing --dump RRD.json\n"
          "       toon-tibber-pricing --settle IMPORT_ENERGY EXPORT_ENERGY IMPORT_PRICE EXPORT_PRICE\n"
          "       toon-tibber-pricing --snapshot-range NOW HISTORY_DAYS\n"
          "       toon-tibber-pricing --snapshot NOW HISTORY_DAYS IE EE IP EP IC ER\n"
          "       toon-tibber-pricing --summary-plan NOW | --summary-json NOW ROWS\n"
          "       toon-tibber-pricing --summary-chunk START END IE EE IP EP IC ER\n",stderr);
    return 2;
}
