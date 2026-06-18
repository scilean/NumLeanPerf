#include <lean/lean.h>

double lean_float_array_inner_product_rank2(size_t n, b_lean_obj_arg x, b_lean_obj_arg y) {
  const double *restrict xp = lean_float_array_cptr(x);
  const double *restrict yp = lean_float_array_cptr(y);
  double acc = 0.0;
  for (size_t i = 0; i < n; i++) {
    for (size_t j = 0; j < n; j++) {
      size_t flat = i * n + j;
      acc += xp[flat] * yp[flat];
    }
  }
  return acc;
}
