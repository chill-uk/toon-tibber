/* Native RRD cumulative Wh -> completed 15-minute slots. No network or writes. */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <inttypes.h>
#include <ctype.h>
#include <string.h>

#define MAX_SAMPLES 4096
#define STEP 300
#define QUARTER 900
#define GRACE 120
#define DAY 86400
struct point { int64_t t, wh; };
struct archive { struct point p[MAX_SAMPLES]; size_t n; };
static struct archive imports, exports;

static int next(FILE *f) {
    int c;
    do { c = fgetc(f); } while (c != EOF && isspace((unsigned char)c));
    return c;
}
static int number(FILE *f, int c, int64_t *v) {
    int64_t n = 0;
    if (c < '0' || c > '9') return 0;
    if (c == '0') {
        c = fgetc(f);
        if (c >= '0' && c <= '9') return 0;
        if (c != EOF) ungetc(c, f);
        *v = 0;
        return 1;
    }
    do {
        if (n > (INT64_MAX - (c - '0')) / 10) return 0;
        n = n * 10 + c - '0';
        c = fgetc(f);
    } while (c >= '0' && c <= '9');
    if (c != EOF) ungetc(c, f);
    *v = n;
    return 1;
}
static int order(const void *a, const void *b) {
    int64_t x = ((const struct point *)a)->t, y = ((const struct point *)b)->t;
    return (x > y) - (x < y);
}
static int parse(FILE *f, struct archive *a) {
    int c;
    if (next(f) != '{') return 0;
    c = next(f);
    if (c == '}') return 0;
    for (;;) {
        int64_t t, v;
        if (c != '"' || !number(f, fgetc(f), &t) ||
            fgetc(f) != '"' || next(f) != ':' || t % STEP ||
            t <= 0 || a->n >= MAX_SAMPLES) return 0;
        c = next(f);
        if (c == 'n') {
            if (fgetc(f) != 'u' || fgetc(f) != 'l' || fgetc(f) != 'l') return 0;
            v = -1;
        } else {
            int neg = c == '-';
            if (!number(f, neg ? fgetc(f) : c, &v)) return 0;
            /* Native integer sentinel and invalid negative counters are missing. */
            if (neg || v >= INT32_MAX) v = -1;
        }
        a->p[a->n].t = t;
        a->p[a->n++].wh = v;
        c = next(f);
        if (c == '}') break;
        if (c != ',') return 0;
        c = next(f);
    }
    if (next(f) != EOF || ferror(f)) return 0;
    qsort(a->p, a->n, sizeof(a->p[0]), order);
    for (size_t i = 1; i < a->n; i++)
        if (a->p[i-1].t == a->p[i].t) return 0;
    return 1;
}
static int load(const char *path, struct archive *a) {
    FILE *f = fopen(path, "r");
    if (!f) return 0;
    int ok = parse(f, a);
    fclose(f);
    return ok;
}
static int64_t value(const struct archive *a, int64_t t) {
    size_t lo = 0, hi = a->n;
    while (lo < hi) {
        size_t mid = lo + (hi-lo)/2;
        if (a->p[mid].t == t) return a->p[mid].wh;
        if (a->p[mid].t < t) lo = mid + 1; else hi = mid;
    }
    return -1;
}
static int64_t delta(const struct archive *a, int64_t start, int step_length) {
    int64_t initial = value(a, start), last = initial;
    if (initial < 0) return -1;
    for (int step = step_length; step <= QUARTER; step += step_length) {
        int64_t v = value(a, start + step);
        if (v < 0 || v < last) return -1; /* gap/reset/wrap */
        last = v;
    }
    return last - initial;
}
static int argnum(const char *s, int64_t *v) {
    int64_t n = 0;
    if (!*s) return 0;
    for (; *s; s++) {
        if (*s < '0' || *s > '9' || n > (INT64_MAX-(*s-'0'))/10) return 0;
        n = n*10 + *s-'0';
    }
    *v = n;
    return 1;
}
int main(int argc, char **argv) {
    if (argc == 3 && !strcmp(argv[1], "--dump")) {
        if (!load(argv[2], &imports)) {
            fputs("Invalid RRD readback response\n", stderr);
            return 1;
        }
        for (size_t i = 0; i < imports.n; i++) {
            printf("%" PRId64 ",", imports.p[i].t);
            if (imports.p[i].wh >= 0) printf("%" PRId64, imports.p[i].wh);
            putchar('\n');
        }
        return ferror(stdout) ? 1 : 0;
    }
    int64_t now, days, start, end;
    int step_length=STEP;
    const char *infile, *outfile;
    if (argc==7 && !strcmp(argv[1],"--counters")) {
        infile=argv[2]; outfile=argv[3]; step_length=QUARTER;
        if (!argnum(argv[4],&now) || !argnum(argv[5],&start) ||
            !argnum(argv[6],&end) || now<INT64_C(1577836800) ||
            now>=INT32_MAX || start<INT64_C(1577836800) || start%QUARTER ||
            end%QUARTER || end<=start || end>(now-GRACE)/QUARTER*QUARTER ||
            end-start>7*DAY) {
            fputs("Invalid native counter window (max seven days per request)\n",stderr);
            return 2;
        }
    } else {
        if ((argc != 5 && argc != 6) || !argnum(argv[3], &now) || !argnum(argv[4], &days) ||
            now < 2 * DAY * 7 || now > INT64_C(4102444800) || days < 1 || days > 7) {
            fputs("Usage: toon-tibber-quarter IMPORT.json EXPORT.json NOW_EPOCH DAYS(1..7) [START_EPOCH]\n"
                  "       toon-tibber-quarter --counters IMPORT.json EXPORT.json NOW_EPOCH START_EPOCH END_EPOCH\n", stderr);
            return 2;
        }
        infile=argv[1]; outfile=argv[2];
        end = (now - GRACE) / QUARTER * QUARTER;
        start = ((now - days * DAY + QUARTER - 1) / QUARTER) * QUARTER;
        if (argc == 6) {
            int64_t requested;
            if (!argnum(argv[5], &requested) || requested % QUARTER ||
                requested < start || requested > end) {
                fputs("Invalid requested start boundary\n", stderr);
                return 2;
            }
            start = requested;
        }
    }
    if (!load(infile, &imports) || !load(outfile, &exports)) {
        fputs("Invalid native RRD response; no output\n", stderr);
        return 1;
    }
    if (step_length==QUARTER) {
        /* Accept absent/null boundaries as missing, not zero. Reject a
           response with off-grid or out-of-request samples rather than
           accidentally treating a different RRA as a native quarter. */
        const struct archive *a[2]={&imports,&exports};
        for (int j=0;j<2;j++) {
            for (size_t i=0;i<a[j]->n;i++) {
                int64_t t=a[j]->p[i].t;
                if (t%QUARTER || t<start || t>end) {
                    fputs("Unexpected native counter range\n",stderr); return 1;
                }
            }
        }
    }
    /* Treat labels as bin ends. Grace excludes current/just-closed bins. */
    puts("start_epoch,end_epoch,import_wh,export_wh");
    for (; start < end; start += QUARTER) {
        int64_t in = delta(&imports, start, step_length), out = delta(&exports, start, step_length);
        printf("%" PRId64 ",%" PRId64 ",", start, start + QUARTER);
        if (in >= 0) printf("%" PRId64, in);
        putchar(',');
        if (out >= 0) printf("%" PRId64, out);
        putchar('\n');
    }
    return ferror(stdout) ? 1 : 0;
}
