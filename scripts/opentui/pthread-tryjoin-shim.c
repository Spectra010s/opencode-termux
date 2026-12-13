/* pthread-tryjoin-shim.c — a nonblocking thread completion probe for bionic.
 *
 * OpenTUI's clipboard host declares pthread_tryjoin_np, which is a glibc
 * extension. Bionic has no such symbol, so the library keeps an undefined
 * DT_NEEDED reference that fails the Android loader. This file supplies an
 * equivalent: pthread_kill(thread, 0) reports a running thread as busy, and a
 * dead one is reaped with pthread_join.
 *
 * Compiled on every Android target; unlike the TLSDESC shim it has no
 * architecture-specific assembly.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <pthread.h>

int pthread_tryjoin_np(pthread_t thread, void **retval) {
  int rc = pthread_kill(thread, 0);
  if (rc == 0) return EBUSY;
  if (rc == ESRCH) return pthread_join(thread, retval);
  return rc;
}
