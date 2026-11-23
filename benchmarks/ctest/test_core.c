/* Unit test of NumLeanPerf/Blas/c/core.c: naive C and OpenBLAS against a reference on logical (i,j) indexing.
   cc -O3 -march=native -ffp-contract=off -DHAVE_OPENBLAS -INumLeanPerf/Blas/c benchmarks/ctest/test_core.c \
      NumLeanPerf/Blas/c/core.c -lopenblas -o test_core */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "blasperf.h"

static double val(size_t i, int seed) { return (double)((i * 17 + 13 + seed * 7) % 1024) / 512.0 - 1.0; }

/* storage index of logical (i,j) of a matrix of layout l */
static size_t midx(int l, size_t n, size_t i, size_t j) { return l == 0 ? i * n + j : l == 1 ? i * 2 * n + j : i + n * j; }

static void put(int prec, void* buf, size_t k, double v) { if (prec == 0) ((float*)buf)[k] = (float)v; else ((double*)buf)[k] = v; }
static double get(int prec, const void* buf, size_t k) { return prec == 0 ? ((const float*)buf)[k] : ((const double*)buf)[k]; }

static int fails = 0, checks = 0;

static void cmp(const char* what, int prec, size_t n, const double* ref, const double* got, size_t len) {
    double tol = prec == 0 ? 1e-5 : 1e-12, scale = 1e-30;
    for (size_t i = 0; i < len; i++) scale = fmax(scale, fabs(ref[i]));
    /* the error of a sum of n terms grows like n eps */
    double e = 0;
    for (size_t i = 0; i < len; i++) e = fmax(e, fabs(ref[i] - got[i]));
    checks++;
    if (!(e <= tol * scale * (double)(n > 8 ? n : 8) / 8.0 + 1e-300)) {
        fails++;
        printf("FAIL %s n=%zu: err %.3g scale %.3g\n", what, n, e, scale);
    }
}

static const double ALPHA = 0.001;

int main(void) {
    size_t ns[] = {1, 2, 3, 7, 16, 33};
    const char* kn[] = {"axpy", "dot", "gemv", "ger", "gemm", "gemm_batched"};
    const char* ln[] = {"contig", "strided", "colmajor"};
    int have_ob = blasperf_available(1);
    printf("openblas available: %d\n", have_ob);
    for (int prec = 0; prec < 2; prec++)
    for (int kernel = 0; kernel < 6; kernel++)
    for (int layout = 0; layout < 3; layout++)
    for (size_t t = 0; t < sizeof ns / sizeof *ns; t++) {
        size_t n = ns[t], batch = kernel == 5 ? 3 : 1;
        if (kernel < 2 && layout == 2) continue;
        size_t na = blasperf_elems(kernel, layout, n, batch, 0), nb = blasperf_elems(kernel, layout, n, batch, 1),
               nc = blasperf_elems(kernel, layout, n, batch, 2);
        size_t es = prec == 0 ? 4 : 8;
        void *a = calloc(na + 1, es), *b = calloc(nb + 1, es), *c0 = calloc(nc + 1, es);
        for (size_t i = 0; i < na; i++) put(prec, a, i, val(i, 1));
        for (size_t i = 0; i < nb; i++) put(prec, b, i, val(i, 2));
        for (size_t i = 0; i < nc; i++) put(prec, c0, i, val(i, 3));
        /* logical reference, from the stored (rounded) inputs */
        size_t vinc = layout == 1 ? 2 : 1, ms = na / (kernel == 5 ? batch : 1);
        double* ref = calloc(nc + 1, sizeof(double));
        double* got = calloc(nc + 1, sizeof(double));
        size_t reflen = nc;
        switch (kernel) {
        case 0: for (size_t i = 0; i < n; i++) ref[i * vinc] = get(prec, c0, i * vinc) + ALPHA * get(prec, a, i * vinc);
                for (size_t i = 0; i < nc; i++) if (i % vinc) ref[i] = get(prec, c0, i);
                break;
        case 1: { double s = 0; for (size_t i = 0; i < n; i++) s += get(prec, a, i * vinc) * get(prec, b, i * vinc); ref[0] = s; break; }
        case 2: for (size_t i = 0; i < n; i++) { double s = 0;
                    for (size_t j = 0; j < n; j++) s += get(prec, a, midx(layout, n, i, j)) * get(prec, b, j * vinc);
                    ref[i] = s; }
                break;
        case 3: for (size_t i = 0; i < nc; i++) ref[i] = get(prec, c0, i);
                for (size_t i = 0; i < n; i++) for (size_t j = 0; j < n; j++)
                    ref[midx(layout, n, i, j)] += ALPHA * get(prec, a, i * vinc) * get(prec, b, j * vinc);
                break;
        default: for (size_t k = 0; k < batch; k++) for (size_t i = 0; i < n; i++) for (size_t j = 0; j < n; j++) {
                    double s = 0;
                    for (size_t q = 0; q < n; q++)
                        s += get(prec, a, k * ms + midx(layout, n, i, q)) * get(prec, b, k * ms + midx(layout, n, q, j));
                    ref[k * n * n + i * n + j] = s; }
        }
        for (int backend = 0; backend < 2; backend++) {
            if (backend == 1 && !have_ob) continue;
            void* c = malloc((nc + 1) * es);
            memcpy(c, c0, (nc + 1) * es);
            int st = blasperf_run(backend, kernel, layout, prec, n, batch, a, b, c);
            char what[128];
            snprintf(what, sizeof what, "%s %s %s %s", backend ? "openblas" : "naive", kn[kernel], ln[layout], prec ? "f64" : "f32");
            if (st) { printf("FAIL %s: status %d\n", what, st); fails++; checks++; free(c); continue; }
            for (size_t i = 0; i < nc; i++) got[i] = get(prec, c, i);
            if (kernel == 1) reflen = 1;
            cmp(what, prec, n, ref, got, reflen);
            if (backend == 1) {   /* naive against OpenBLAS directly */
                void* cn = malloc((nc + 1) * es);
                memcpy(cn, c0, (nc + 1) * es);
                blasperf_run(0, kernel, layout, prec, n, batch, a, b, cn);
                double* g2 = calloc(nc + 1, sizeof(double));
                for (size_t i = 0; i < reflen; i++) g2[i] = get(prec, cn, i);
                cmp(what, prec, n, g2, got, reflen);
                free(g2); free(cn);
            }
            free(c);
        }
        free(a); free(b); free(c0); free(ref); free(got);
    }
    printf("%d checks, %d failures\n", checks, fails);
    return fails != 0;
}
