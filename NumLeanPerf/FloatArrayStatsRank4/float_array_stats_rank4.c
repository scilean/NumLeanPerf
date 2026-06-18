#include <lean/lean.h>

double lean_float_array_stats_rank4(size_t n, b_lean_obj_arg xs) {
  const double *xp = lean_float_array_cptr(xs);
  double sum = 0.0;
  double norm2 = 0.0;
  double max = -1.0;
  double min = 1.0e100;
  for (size_t i = 0; i < n; i++) {
    for (size_t j = 0; j < n; j++) {
      for (size_t k = 0; k < n; k++) {
        for (size_t l = 0; l < n; l++) {
          size_t flat = ((i * n + j) * n + k) * n + l;
          double x = xp[flat];
          sum += x;
          norm2 += x * x;
          max = max < x ? x : max;
          min = x < min ? x : min;
        }
      }
    }
  }
  return sum + norm2 + max + min;
}
