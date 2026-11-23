/* Lean ABI wrappers of core.c. Lean side (arrays: FloatArray for f64, ByteArray for f32, both are sarrays):
 *
 *   @[extern "lean_blasperf_run"] opaque run (backend kernel layout prec : UInt8) (n batch : USize)
 *       (a : @& FloatArray) (b : @& FloatArray) (c : FloatArray) : FloatArray       -- (ByteArray for f32: same symbol)
 *   @[extern "lean_blasperf_last_status"] opaque lastStatus (u : Unit) : UInt32
 *   @[extern "lean_blasperf_available"] opaque available (backend : UInt8) : UInt8
 *   @[extern "lean_blasperf_info"] opaque info : BaseIO String
 *   @[extern "lean_blasperf_cublas_prepare"] opaque cublasPrepare (kernel layout prec : UInt8) (n batch : USize)
 *       (a : @& FloatArray) (b : @& FloatArray) (c : @& FloatArray) : BaseIO UInt32
 *   @[extern "lean_blasperf_cublas_step"] opaque cublasStep : BaseIO UInt32
 *   @[extern "lean_blasperf_cublas_sync"] opaque cublasSync : BaseIO Float
 */
#include <lean/lean.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "blasperf.h"

static _Thread_local uint32_t last_status = 0;

uint32_t lean_blasperf_last_status(lean_obj_arg unit) {
    (void)unit;
    return last_status;
}

uint8_t lean_blasperf_available(uint8_t backend) { return (uint8_t)blasperf_available(backend); }

/* in place when `c` is exclusive, else a copy */
static lean_object* own_sarray(lean_obj_arg c) {
    if (lean_is_exclusive(c)) return c;
    size_t sz = lean_sarray_size(c), es = lean_sarray_elem_size(c);
    lean_object* r = lean_alloc_sarray(es, sz, sz);
    memcpy(lean_sarray_cptr(r), lean_sarray_cptr(c), sz * es);
    lean_dec(c);
    return r;
}

lean_obj_res lean_blasperf_run(uint8_t backend, uint8_t kernel, uint8_t layout, uint8_t prec, size_t n, size_t batch,
                               b_lean_obj_arg a, b_lean_obj_arg b, lean_obj_arg c) {
    c = own_sarray(c);
    last_status = (uint32_t)blasperf_run(backend, kernel, layout, prec, n, batch, lean_sarray_cptr(a),
                                         lean_sarray_cptr(b), lean_sarray_cptr(c));
    return c;
}

lean_obj_res lean_blasperf_cublas_prepare(uint8_t kernel, uint8_t layout, uint8_t prec, size_t n, size_t batch,
                                          b_lean_obj_arg a, b_lean_obj_arg b, b_lean_obj_arg c, lean_obj_arg w) {
    (void)w;
    int st = blasperf_cublas_prepare(kernel, layout, prec, n, batch, lean_sarray_cptr(a), lean_sarray_cptr(b),
                                     lean_sarray_cptr(c));
    return lean_io_result_mk_ok(lean_box_uint32((uint32_t)st));
}

lean_obj_res lean_blasperf_cublas_step(lean_obj_arg w) {
    (void)w;
    return lean_io_result_mk_ok(lean_box_uint32((uint32_t)blasperf_cublas_step()));
}

lean_obj_res lean_blasperf_cublas_sync(lean_obj_arg w) {
    (void)w;
    double s = 0;
    int st = blasperf_cublas_sync(&s);
    if (st) s = __builtin_nan("");
    return lean_io_result_mk_ok(lean_box_float(s));
}

lean_obj_res lean_blasperf_info(lean_obj_arg w) {
    (void)w;
    const char* ob = blasperf_openblas_config();
    const char* dev = blasperf_cuda_device();
    char buf[1024];
    snprintf(buf, sizeof buf, "{\"openblas\":%s%s%s,\"cublas\":%s,\"cuda_device\":%s%s%s}", ob ? "\"" : "null",
             ob ? ob : "", ob ? "\"" : "", blasperf_available(2) ? "true" : "false", dev ? "\"" : "null", dev ? dev : "",
             dev ? "\"" : "");
    return lean_io_result_mk_ok(lean_mk_string(buf));
}

lean_obj_res lean_blasperf_openblas_config(lean_obj_arg u) {
    (void)u;
    const char* ob = blasperf_openblas_config();
    return lean_mk_string(ob ? ob : "");
}

lean_obj_res lean_blasperf_cuda_device(lean_obj_arg u) {
    (void)u;
    const char* dev = blasperf_cuda_device();
    return lean_mk_string(dev ? dev : "");
}

