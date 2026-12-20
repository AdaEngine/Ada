#include "gravity_compiler.h"
#include "gravity_core.h"
#include "gravity_macros.h"
#include "gravity_vm.h"
#include <stdio.h>
#include <string.h>
#include <windows.h>

static unsigned collections;
static double pause;
static void stats(double total, double mark, double sweep, uint32_t before,
                  uint32_t after, gravity_int_t b, gravity_int_t a) {
  ++collections;
  pause += total;
}
static double now(void) {
  LARGE_INTEGER t, f;
  QueryPerformanceFrequency(&f);
  QueryPerformanceCounter(&t);
  return 1000.0 * t.QuadPart / f.QuadPart;
}
int main(int argc, char **argv) {
  if (argc != 2)
    return 7;
  FILE *fixture = fopen(argv[1], "rb");
  if (!fixture)
    return 8;
  char data[4096] = {0};
  size_t size = fread(data, 1, sizeof data - 1, fixture);
  if (!feof(fixture) || !size)
    return 9;
  fclose(fixture);
  gravity_delegate_t d = {0};
  gravity_vm *v = gravity_vm_new(&d);
  gravity_compiler_t *c = gravity_compiler_create(&d);
  gravity_closure_t *fn = gravity_compiler_run(c, data, size, 0, true, false);
  if (!fn)
    return 10;
  gravity_compiler_transfer(c, v);
  gravity_compiler_free(c);
  if (!gravity_vm_runmain(v, fn))
    return 11;
  gravity_value_t result = gravity_vm_result(v);
  if (!VALUE_ISA_INT(result) || result.n != 0)
    return 12;
  gravity_vm_free(v);
  gravity_core_free();
  fprintf(stderr, "Damage.ada passed all four cases.\n");
  const char *labels[] = {"scalar", "temporary", "reuse"};
  const char *code[] = {
      "func main() { var i = 0; var sum = 0; while (i < 100000) { var x = i; "
      "var y = 1; sum += x + y; i += 1; } return sum; }",
      "func main() { var i = 0; var sum = 0; while (i < 100000) { var p = [i, "
      "1]; sum += p[0] + p[1]; i += 1; } return sum; }",
      "func main() { var i = 0; var sum = 0; var p = [0, 1]; while (i < "
      "100000) { p[0] = i; sum += p[0] + p[1]; i += 1; } return sum; }"};
  puts("case,iteration,ms,result,collections,gc_ms");
  gravity_gc_set_statistics_callback(stats);
  for (int j = 0; j < 3; j++) {
    gravity_delegate_t delegate = {0};
    for (int i = -4; i <= 51; i++) {
      gravity_vm *vm = gravity_vm_new(&delegate);
      gravity_gc_set_allocation_budget(vm, 4096);
      gravity_compiler_t *compiler = gravity_compiler_create(&delegate);
      double t = now();
      gravity_closure_t *cl = gravity_compiler_run(
          compiler, code[j], strlen(code[j]), 0, true, false);
      double compile = now() - t;
      if (!cl)
        return 2;
      gravity_compiler_transfer(compiler, vm);
      gravity_compiler_free(compiler);
      if (!gravity_vm_runmain(vm, cl))
        return 3;
      gravity_value_t r = gravity_vm_result(vm);
      if (!VALUE_ISA_INT(r) || r.n != 5000050000LL) {
        fprintf(stderr, "bad result %lld\n", (long long)r.n);
        return 4;
      }
      if (i > 0)
        printf("%s.compile,%d,%.6f,%lld,,\n", labels[j], i, compile,
               (long long)r.n);
      if (i == 51) {
        for (int k = -4; k <= 51; k++) {
          collections = 0;
          pause = 0;
          t = now();
          if (!gravity_vm_runmain(vm, NULL))
            return 5;
          double run = now() - t;
          r = gravity_vm_result(vm);
          if (!VALUE_ISA_INT(r) || r.n != 5000050000LL)
            return 6;
          if (k > 0)
            printf("%s.vm,%d,%.6f,%lld,%u,%.6f\n", labels[j], k, run,
                   (long long)r.n, collections, pause);
        }
      }
      gravity_vm_free(vm);
      gravity_core_free();
    }
  }
  return 0;
}
