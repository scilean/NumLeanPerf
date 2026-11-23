/* Naive kernels, instantiated twice by core.c (T = float / double, SFX = f32 / f64).
   Plain loops with explicit strides, element (i,j) at i*rs + j*cs: the same arithmetic as the Lean versions. */
#define CAT_(a, b) a##_##b
#define CAT(a, b) CAT_(a, b)
#define FN(name) CAT(name, SFX)

static void FN(naive_axpy)(size_t n, T a, const T* x, size_t incx, T* y, size_t incy) {
    for (size_t i = 0; i < n; i++)
        y[i * incy] = y[i * incy] + a * x[i * incx];
}

static void FN(naive_dot)(size_t n, const T* x, size_t incx, const T* y, size_t incy, T* out) {
    T sum = 0;
    for (size_t i = 0; i < n; i++)
        sum = sum + x[i * incx] * y[i * incy];
    out[0] = sum;
}

static void FN(naive_gemv)(size_t n, const T* A, size_t rs, size_t cs, const T* x, size_t incx, T* y) {
    for (size_t i = 0; i < n; i++) {
        T sum = 0;
        for (size_t j = 0; j < n; j++)
            sum = sum + A[i * rs + j * cs] * x[j * incx];
        y[i] = sum;
    }
}

static void FN(naive_ger)(size_t n, T a, const T* x, size_t incx, const T* y, size_t incy, T* A, size_t rs, size_t cs) {
    for (size_t i = 0; i < n; i++)
        for (size_t j = 0; j < n; j++)
            A[i * rs + j * cs] = A[i * rs + j * cs] + a * x[i * incx] * y[j * incy];
}

/* C (row-major, ldc = n) = A B */
static void FN(naive_gemm)(size_t n, const T* A, size_t ars, size_t acs, const T* B, size_t brs, size_t bcs, T* C) {
    for (size_t i = 0; i < n; i++)
        for (size_t j = 0; j < n; j++) {
            T sum = 0;
            for (size_t k = 0; k < n; k++)
                sum = sum + A[i * ars + k * acs] * B[k * brs + j * bcs];
            C[i * n + j] = sum;
        }
}

#undef FN
#undef CAT
#undef CAT_
