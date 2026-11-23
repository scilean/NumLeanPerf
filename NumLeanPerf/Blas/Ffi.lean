/-!
# FFI to the C backends (`Blas/c/`): naive C, OpenBLAS, cuBLAS

`FloatArray` carries `Float64` data, `ByteArray` carries `Float32` data (little-endian IEEE singles); the C side
sees only the byte buffer. `backend`: 0 naive C, 1 OpenBLAS, 2 cuBLAS (through `cublas*` only).
-/

namespace NumLeanPerf.Blas.Ffi

@[extern "lean_blasperf_run"]
opaque run64 (backend kernel layout prec : UInt8) (n batch : USize) (a : @& FloatArray) (b : @& FloatArray)
    (c : FloatArray) : FloatArray

@[extern "lean_blasperf_run"]
opaque run32 (backend kernel layout prec : UInt8) (n batch : USize) (a : @& ByteArray) (b : @& ByteArray)
    (c : ByteArray) : ByteArray

/-- The status of the last `run*` (`0` ok, `3` backend unavailable, `4` unsupported combination). -/
@[extern "lean_blasperf_last_status"] opaque lastStatus (u : Unit) : UInt32

@[extern "lean_blasperf_available"] opaque available (backend : UInt8) : UInt8

/-- The OpenBLAS configuration string, `""` when built without OpenBLAS. -/
@[extern "lean_blasperf_openblas_config"] opaque openblasConfig (u : Unit) : String

/-- The name of the CUDA device, `""` without cuBLAS. -/
@[extern "lean_blasperf_cuda_device"] opaque cudaDevice (u : Unit) : String

/-- JSON: `{"openblas":..,"cublas":..,"cuda_device":..}`. -/
@[extern "lean_blasperf_info"] opaque info : IO String

@[extern "lean_blasperf_cublas_prepare"]
opaque cublasPrepare64 (kernel layout prec : UInt8) (n batch : USize) (a : @& FloatArray) (b : @& FloatArray)
    (c : @& FloatArray) : IO UInt32

@[extern "lean_blasperf_cublas_prepare"]
opaque cublasPrepare32 (kernel layout prec : UInt8) (n batch : USize) (a : @& ByteArray) (b : @& ByteArray)
    (c : @& ByteArray) : IO UInt32

@[extern "lean_blasperf_cublas_step"] opaque cublasStep : IO UInt32
@[extern "lean_blasperf_cublas_sync"] opaque cublasSync : IO Float

end NumLeanPerf.Blas.Ffi
