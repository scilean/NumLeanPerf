/* C backends of the BLAS comparison: naive C (backend 0), OpenBLAS (1, -DHAVE_OPENBLAS), cuBLAS (2, -DHAVE_CUBLAS).
   Pure pointers, no Lean dependency; the Lean ABI wrappers are in lean_wrappers.c. See README of the project.

   kernels: 0 axpy 1 dot 2 gemv 3 ger 4 gemm 5 gemm-batched; layouts: 0 contig 1 strided 2 colmajor; prec: 0 f32 1 f64.
   Link: -lopenblas (HAVE_OPENBLAS); -L$CUDA_HOME/lib64 -lcublas -lcudart (HAVE_CUBLAS, -I$CUDA_HOME/include). */
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "blasperf.h"

#define T float
#define SFX f32
#include "naive_impl.h"
#undef T
#undef SFX
#define T double
#define SFX f64
#include "naive_impl.h"
#undef T
#undef SFX

static const double ALPHA = 0.001;

typedef struct {
    size_t vinc;          /* vector increment */
    size_t rs, cs;        /* matrix strides (A, B) */
    size_t mstride;       /* elements between batch matrices */
    size_t veclen, matlen;/* elements of one vector / matrix array */
} geo_t;

static int geometry(int kernel, int layout, size_t n, geo_t* g) {
    if (layout < 0 || layout > 2 || kernel < 0 || kernel > 5) return 4;
    if ((kernel == 0 || kernel == 1) && layout == 2) return 4;
    g->vinc = layout == 1 ? 2 : 1;
    g->veclen = n * g->vinc;
    if (layout == 0) { g->rs = n; g->cs = 1; g->mstride = n * n; }
    else if (layout == 1) { g->rs = 2 * n; g->cs = 1; g->mstride = 2 * n * n; }
    else { g->rs = 1; g->cs = n; g->mstride = n * n; }
    g->matlen = g->mstride;
    return 0;
}

size_t blasperf_elems(int kernel, int layout, size_t n, size_t batch, int operand) {
    geo_t g;
    if (geometry(kernel, layout, n, &g)) return 0;
    switch (kernel) {
    case 0: return operand == 0 ? g.veclen : operand == 1 ? 0 : g.veclen;
    case 1: return operand == 2 ? 1 : g.veclen;
    case 2: return operand == 0 ? g.matlen : operand == 1 ? g.veclen : n;
    case 3: return operand == 2 ? g.matlen : g.veclen;
    case 4: return operand == 2 ? n * n : g.matlen;
    default: return operand == 2 ? batch * n * n : batch * g.matlen;
    }
}

static int run_naive(int kernel, int layout, int prec, size_t n, size_t batch, const void* a, const void* b, void* c) {
    geo_t g;
    int st = geometry(kernel, layout, n, &g);
    if (st) return st;
#define NAIVE(T, SFX)                                                                                           \
    {                                                                                                           \
        const T* A = a; const T* B = b; T* C = c;                                                               \
        switch (kernel) {                                                                                       \
        case 0: naive_axpy_##SFX(n, (T)ALPHA, A, g.vinc, C, g.vinc); break;                                     \
        case 1: naive_dot_##SFX(n, A, g.vinc, B, g.vinc, C); break;                                             \
        case 2: naive_gemv_##SFX(n, A, g.rs, g.cs, B, g.vinc, C); break;                                        \
        case 3: naive_ger_##SFX(n, (T)ALPHA, A, g.vinc, B, g.vinc, C, g.rs, g.cs); break;                       \
        case 4: naive_gemm_##SFX(n, A, g.rs, g.cs, B, g.rs, g.cs, C); break;                                    \
        default:                                                                                                \
            for (size_t k = 0; k < batch; k++)                                                                  \
                naive_gemm_##SFX(n, A + k * g.mstride, g.rs, g.cs, B + k * g.mstride, g.rs, g.cs, C + k * n * n);\
        }                                                                                                       \
    }
    if (prec == 0) NAIVE(float, f32) else NAIVE(double, f64)
    return 0;
}

/* ---------------------------------------------------------------- OpenBLAS */
#ifdef HAVE_OPENBLAS
enum { CblasRowMajor = 101, CblasColMajor = 102, CblasNoTrans = 111, CblasTrans = 112 };
extern void openblas_set_num_threads(int);
extern char* openblas_get_config(void);
extern void cblas_saxpy(int, float, const float*, int, float*, int);
extern void cblas_daxpy(int, double, const double*, int, double*, int);
extern float cblas_sdot(int, const float*, int, const float*, int);
extern double cblas_ddot(int, const double*, int, const double*, int);
extern void cblas_sgemv(int, int, int, int, float, const float*, int, const float*, int, float, float*, int);
extern void cblas_dgemv(int, int, int, int, double, const double*, int, const double*, int, double, double*, int);
extern void cblas_sger(int, int, int, float, const float*, int, const float*, int, float*, int);
extern void cblas_dger(int, int, int, double, const double*, int, const double*, int, double*, int);
extern void cblas_sgemm(int, int, int, int, int, int, float, const float*, int, const float*, int, float, float*, int);
extern void cblas_dgemm(int, int, int, int, int, int, double, const double*, int, const double*, int, double, double*, int);

static int run_openblas(int kernel, int layout, int prec, size_t n, size_t batch, const void* a, const void* b, void* c) {
    static int once = 0;
    /* the threads of OpenBLAS: OPENBLAS_NUM_THREADS (run.py sets 1, and one per physical core for the tier
       openblas-mt), else 1 */
    if (!once) {
        const char* e = getenv("OPENBLAS_NUM_THREADS");
        int t = e ? atoi(e) : 1;
        openblas_set_num_threads(t > 0 ? t : 1);
        once = 1;
    }
    geo_t g;
    int st = geometry(kernel, layout, n, &g);
    if (st) return st;
    int N = (int)n, inc = (int)g.vinc;
    int order = layout == 2 ? CblasColMajor : CblasRowMajor;
    int lda = layout == 1 ? 2 * N : N;
    int tr = layout == 2 ? CblasTrans : CblasNoTrans; /* gemm: col-major operands read row-major with Trans */
#define OB(T, P, SFX)                                                                                           \
    {                                                                                                           \
        const T* A = a; const T* B = b; T* C = c;                                                               \
        switch (kernel) {                                                                                       \
        case 0: cblas_##P##axpy(N, (T)ALPHA, A, inc, C, inc); break;                                            \
        case 1: C[0] = cblas_##P##dot(N, A, inc, B, inc); break;                                                \
        case 2: cblas_##P##gemv(order, CblasNoTrans, N, N, (T)1, A, lda, B, inc, (T)0, C, 1); break;            \
        case 3: cblas_##P##ger(order, N, N, (T)ALPHA, A, inc, B, inc, C, lda); break;                           \
        case 4: cblas_##P##gemm(CblasRowMajor, tr, tr, N, N, N, (T)1, A, lda, B, lda, (T)0, C, N); break;      \
        default:                                                                                                \
            for (size_t k = 0; k < batch; k++)                                                                  \
                cblas_##P##gemm(CblasRowMajor, tr, tr, N, N, N, (T)1, A + k * g.mstride, lda,                   \
                                B + k * g.mstride, lda, (T)0, C + k * n * n, N);                                \
        }                                                                                                       \
    }
    if (prec == 0) OB(float, s, f32) else OB(double, d, f64)
    return 0;
}
const char* blasperf_openblas_config(void) { return openblas_get_config(); }
#else
static int run_openblas(int kernel, int layout, int prec, size_t n, size_t batch, const void* a, const void* b, void* c) {
    (void)kernel; (void)layout; (void)prec; (void)n; (void)batch; (void)a; (void)b; (void)c;
    return 3;
}
const char* blasperf_openblas_config(void) { return NULL; }
#endif

/* ---------------------------------------------------------------- cuBLAS (UNTESTED: no CUDA on the dev machine) */
#ifdef HAVE_CUBLAS
#include <cublas_v2.h>
#include <cuda_runtime.h>

typedef struct {
    int ready, kernel, layout, prec;
    size_t n, batch, nc;
    void *a, *b, *c, *one; /* device buffers; `one` holds the dot result (device pointer mode) */
    cublasHandle_t h;
} cu_state;
static cu_state S;

#define CK(x) do { int r_ = (int)(x); if (r_) { fprintf(stderr, "%s:%d: cuda/cublas error %d\n", __FILE__, __LINE__, r_); return 5; } } while (0)

int blasperf_cublas_prepare(int kernel, int layout, int prec, size_t n, size_t batch, const void* a, const void* b, void* c) {
    geo_t g;
    int st = geometry(kernel, layout, n, &g);
    if (st) return st;
    if (S.ready) { cudaFree(S.a); cudaFree(S.b); cudaFree(S.c); cublasDestroy(S.h); memset(&S, 0, sizeof S); }
    size_t es = prec == 0 ? 4 : 8;
    size_t na = blasperf_elems(kernel, layout, n, batch, 0), nb = blasperf_elems(kernel, layout, n, batch, 1),
           nc = blasperf_elems(kernel, layout, n, batch, 2);
    CK(cublasCreate(&S.h));
    CK(cublasSetMathMode(S.h, CUBLAS_PEDANTIC_MATH));
    CK(cudaMalloc(&S.a, na * es + 8)); CK(cudaMalloc(&S.b, nb * es + 8)); CK(cudaMalloc(&S.c, nc * es + 8));
    CK(cudaMemcpy(S.a, a, na * es, cudaMemcpyHostToDevice));
    if (nb) CK(cudaMemcpy(S.b, b, nb * es, cudaMemcpyHostToDevice));
    CK(cudaMemcpy(S.c, c, nc * es, cudaMemcpyHostToDevice));
    S.kernel = kernel; S.layout = layout; S.prec = prec; S.n = n; S.batch = batch; S.nc = nc; S.ready = 1;
    return 0;
}

/* cuBLAS is column-major. A row-major matrix stored with ld is the transpose of the column-major one, hence the
   swaps below (C row-major = C^T column-major = B^T A^T). */
int blasperf_cublas_step(void) {
    if (!S.ready) return 4;
    geo_t g;
    geometry(S.kernel, S.layout, S.n, &g);
    int n = (int)S.n, inc = (int)g.vinc, lda = S.layout == 1 ? 2 * n : n;
    int col = S.layout == 2;
    cublasOperation_t t = col ? CUBLAS_OP_T : CUBLAS_OP_N;
    const float sa = (float)ALPHA, s1 = 1.0f, s0 = 0.0f;
    const double da = ALPHA, d1 = 1.0, d0 = 0.0;
    int f = S.prec == 0;
    switch (S.kernel) {
    case 0:
        CK(cublasSetPointerMode(S.h, CUBLAS_POINTER_MODE_HOST));
        CK(f ? cublasSaxpy(S.h, n, &sa, S.a, inc, S.c, inc) : cublasDaxpy(S.h, n, &da, S.a, inc, S.c, inc));
        break;
    case 1:
        CK(cublasSetPointerMode(S.h, CUBLAS_POINTER_MODE_DEVICE));
        CK(f ? cublasSdot(S.h, n, S.a, inc, S.b, inc, S.c) : cublasDdot(S.h, n, S.a, inc, S.b, inc, S.c));
        break;
    case 2: { /* y = A x ; row-major: gemv(T) on the stored (transposed) matrix; col-major: gemv(N) */
        cublasOperation_t o = col ? CUBLAS_OP_N : CUBLAS_OP_T;
        CK(cublasSetPointerMode(S.h, CUBLAS_POINTER_MODE_HOST));
        CK(f ? cublasSgemv(S.h, o, n, n, &s1, S.a, lda, S.b, inc, &s0, S.c, 1)
             : cublasDgemv(S.h, o, n, n, &d1, S.a, lda, S.b, inc, &d0, S.c, 1));
        break; }
    case 3: /* A += a x y^T ; row-major stored A^T += a y x^T */
        CK(cublasSetPointerMode(S.h, CUBLAS_POINTER_MODE_HOST));
        if (col) CK(f ? cublasSger(S.h, n, n, &sa, S.a, inc, S.b, inc, S.c, lda) : cublasDger(S.h, n, n, &da, S.a, inc, S.b, inc, S.c, lda));
        else CK(f ? cublasSger(S.h, n, n, &sa, S.b, inc, S.a, inc, S.c, lda) : cublasDger(S.h, n, n, &da, S.b, inc, S.a, inc, S.c, lda));
        break;
    case 4:
        CK(cublasSetPointerMode(S.h, CUBLAS_POINTER_MODE_HOST));
        if (col) CK(f ? cublasSgemm(S.h, t, t, n, n, n, &s1, S.b, lda, S.a, lda, &s0, S.c, n)
                      : cublasDgemm(S.h, t, t, n, n, n, &d1, S.b, lda, S.a, lda, &d0, S.c, n));
        else CK(f ? cublasSgemm(S.h, t, t, n, n, n, &s1, S.b, lda, S.a, lda, &s0, S.c, n)
                  : cublasDgemm(S.h, t, t, n, n, n, &d1, S.b, lda, S.a, lda, &d0, S.c, n));
        break;
    default:
        CK(cublasSetPointerMode(S.h, CUBLAS_POINTER_MODE_HOST));
        CK(f ? cublasSgemmStridedBatched(S.h, t, t, n, n, n, &s1, S.b, lda, (long long)g.mstride, S.a, lda, (long long)g.mstride, &s0, S.c, n, (long long)n * n, (int)S.batch)
             : cublasDgemmStridedBatched(S.h, t, t, n, n, n, &d1, S.b, lda, (long long)g.mstride, S.a, lda, (long long)g.mstride, &d0, S.c, n, (long long)n * n, (int)S.batch));
    }
    return 0;
}

int blasperf_cublas_sync(double* checksum) {
    if (!S.ready) return 4;
    CK(cudaDeviceSynchronize());
    size_t es = S.prec == 0 ? 4 : 8, idx[3] = {0, S.nc / 2, S.nc - 1};
    double s = 0;
    for (int i = 0; i < (S.nc == 1 ? 1 : 3); i++) {
        double v;
        if (S.prec == 0) { float x; CK(cudaMemcpy(&x, (char*)S.c + idx[i] * es, es, cudaMemcpyDeviceToHost)); v = x; }
        else { double x; CK(cudaMemcpy(&x, (char*)S.c + idx[i] * es, es, cudaMemcpyDeviceToHost)); v = x; }
        s += v;
    }
    *checksum = s;
    return 0;
}

const char* blasperf_cuda_device(void) {
    static char name[256];
    struct cudaDeviceProp p;
    if (cudaGetDeviceProperties(&p, 0)) return NULL;
    snprintf(name, sizeof name, "%s", p.name);
    return name;
}
#else
int blasperf_cublas_prepare(int kernel, int layout, int prec, size_t n, size_t batch, const void* a, const void* b, void* c) {
    (void)kernel; (void)layout; (void)prec; (void)n; (void)batch; (void)a; (void)b; (void)c;
    return 3;
}
int blasperf_cublas_step(void) { return 3; }
int blasperf_cublas_sync(double* checksum) { (void)checksum; return 3; }
const char* blasperf_cuda_device(void) { return NULL; }
#endif

int blasperf_available(int backend) {
    switch (backend) {
    case 0: return 1;
#ifdef HAVE_OPENBLAS
    case 1: return 1;
#endif
#ifdef HAVE_CUBLAS
    case 2: return 1;
#endif
    default: return 0;
    }
}

int blasperf_run(int backend, int kernel, int layout, int prec, size_t n, size_t batch, const void* a, const void* b, void* c) {
    switch (backend) {
    case 0: return run_naive(kernel, layout, prec, n, batch, a, b, c);
    case 1: return run_openblas(kernel, layout, prec, n, batch, a, b, c);
    default: return 3; /* cuBLAS runs through prepare/step/sync */
    }
}
