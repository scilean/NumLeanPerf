#include <lean/lean.h>

double lean_float_array_inner_product_rank4(size_t n, b_lean_obj_arg x, b_lean_obj_arg y) {
  const double *restrict xp = lean_float_array_cptr(x);
  const double *restrict yp = lean_float_array_cptr(y);
  double acc = 0.0;
  for (size_t i = 0; i < n; i++) {
    for (size_t j = 0; j < n; j++) {
      for (size_t k = 0; k < n; k++) {
        for (size_t l = 0; l < n; l++) {
          size_t flat = ((i * n + j) * n + k) * n + l;
          acc += xp[flat] * yp[flat];
        }
      }
    }
  }
  return acc;
}
