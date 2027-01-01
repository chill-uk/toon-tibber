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
static struct point archives[4][MAX_POINTS];
static int counts[4];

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
int main(int argc,char **argv) {
    int64_t adjustment=0;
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
          "       toon-tibber-pricing --settle IMPORT_ENERGY EXPORT_ENERGY IMPORT_PRICE EXPORT_PRICE\n",stderr);
    return 2;
}
