#ifndef BLASPERF_H
#define BLASPERF_H
#include <stddef.h>
int blasperf_run(int backend, int kernel, int layout, int prec, size_t n, size_t batch, const void* a, const void* b, void* c);
int blasperf_available(int backend);
/* element counts of operand 0 (a), 1 (b), 2 (c) */
size_t blasperf_elems(int kernel, int layout, size_t n, size_t batch, int operand);
int blasperf_cublas_prepare(int kernel, int layout, int prec, size_t n, size_t batch, const void* a, const void* b, void* c);
int blasperf_cublas_step(void);
int blasperf_cublas_sync(double* checksum);
const char* blasperf_openblas_config(void);
const char* blasperf_cuda_device(void);
#endif
