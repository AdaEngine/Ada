#ifndef GRAVITY_QUERY_H
#define GRAVITY_QUERY_H

#include "gravity_ast.h"

// Optional, bounded program for a direct, synchronous @system query loop.
// The caller owns a non-null result and must release it with mem_free.
char *gravity_query_program(const gnode_loop_stmt_t *loop);

#endif
