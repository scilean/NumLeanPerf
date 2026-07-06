#include <lean/lean.h>

static lean_obj_res lean_tensor_float64_binary(b_lean_obj_arg xs, b_lean_obj_arg ys, char op) {
  size_t n = lean_sarray_size(xs);
  lean_obj_res out = lean_alloc_sarray(sizeof(double), n, n);
  const double *restrict xp = lean_float_array_cptr(xs);
  const double *restrict yp = lean_float_array_cptr(ys);
  double *restrict rp = lean_float_array_cptr(out);
  for (size_t i = 0; i < n; i++) {
    switch (op) {
    case '+':
      rp[i] = xp[i] + yp[i];
      break;
    case '-':
      rp[i] = xp[i] - yp[i];
      break;
    default:
      rp[i] = xp[i] * yp[i];
      break;
    }
  }
  return out;
}

lean_obj_res lean_tensor_float64_add(b_lean_obj_arg xs, b_lean_obj_arg ys) {
  return lean_tensor_float64_binary(xs, ys, '+');
}

lean_obj_res lean_tensor_float64_sub(b_lean_obj_arg xs, b_lean_obj_arg ys) {
  return lean_tensor_float64_binary(xs, ys, '-');
}

lean_obj_res lean_tensor_float64_mul(b_lean_obj_arg xs, b_lean_obj_arg ys) {
  return lean_tensor_float64_binary(xs, ys, '*');
}

double lean_tensor_float64_dot(b_lean_obj_arg xs, b_lean_obj_arg ys) {
  size_t n = lean_sarray_size(xs);
  const double *restrict xp = lean_float_array_cptr(xs);
  const double *restrict yp = lean_float_array_cptr(ys);
  double acc = 0.0;
  for (size_t i = 0; i < n; i++) {
    acc += xp[i] * yp[i];
  }
  return acc;
}

lean_obj_res lean_tensor_float64_matvec(size_t n, b_lean_obj_arg a, b_lean_obj_arg x) {
  lean_obj_res out = lean_alloc_sarray(sizeof(double), n, n);
  const double *restrict ap = lean_float_array_cptr(a);
  const double *restrict xp = lean_float_array_cptr(x);
  double *restrict rp = lean_float_array_cptr(out);
  for (size_t i = 0; i < n; i++) {
    double acc = 0.0;
    for (size_t j = 0; j < n; j++) {
      acc += ap[i * n + j] * xp[j];
    }
    rp[i] = acc;
  }
  return out;
}
