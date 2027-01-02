#include "gravity_query.h"
#include "../shared/gravity_memory.h"
#include <inttypes.h>
#include <stdio.h>
#include <string.h>

// The descriptor is a constant in the compiled function. Both backends keep
// the original iterator. The host resolves every path to a checked field slot
// before accepting any work. No script text or identifiers are evaluated.
enum { QUERY_BYTES = 2048, QUERY_ALIASES = 16, QUERY_STORES = 32 };

typedef struct {
    const gnode_var_t *variable;
    const char *component;
    bool used;
} query_alias;

typedef struct {
    const gnode_var_t *row;
    query_alias aliases[QUERY_ALIASES];
    size_t count;
} query_scope;

typedef struct {
    const char *component;
    const char *key;
} query_field;

static bool annotated(const gnode_t *node, const char *name) {
    for (size_t i = 0; i < gnode_array_size(node->annotations); ++i) {
        const gravity_annotation_t *attribute = gnode_array_get(node->annotations, i);
        if (!strcmp(attribute->identifier, name)) return true;
    }
    return false;
}

static const gnode_var_t *variable(const gnode_t *node) {
    if (!node || node->tag != NODE_VARIABLE_DECL) return NULL;
    gnode_r *decls = ((const gnode_variable_decl_t *)node)->decls;
    if (gnode_array_size(decls) != 1) return NULL;
    const gnode_var_t *var = (const gnode_var_t *)gnode_array_get(decls, 0);
    return var && !var->upvalue && !var->iscomputed ? var : NULL;
}

static const char *member(const gnode_postfix_expr_t *path, size_t index) {
    const gnode_postfix_subexpr_t *part = (const gnode_postfix_subexpr_t *)gnode_array_get(path->list, index);
    if (!part || part->base.tag != NODE_ACCESS_EXPR || !part->expr || part->expr->tag != NODE_IDENTIFIER_EXPR) return NULL;
    const char *key = ((const gnode_identifier_expr_t *)part->expr)->value;
    return key && key[0] && !strpbrk(key, ".; #") ? key : NULL;
}

static const gnode_var_t *base_variable(const gnode_postfix_expr_t *path) {
    if (path->is_await || !path->id || path->id->tag != NODE_IDENTIFIER_EXPR) return NULL;
    const gnode_identifier_expr_t *id = (const gnode_identifier_expr_t *)path->id;
    if (id->location.type != LOCATION_LOCAL || !id->symbol || id->symbol->tag != NODE_VARIABLE) return NULL;
    return (const gnode_var_t *)id->symbol;
}

static bool bind_alias(query_scope *scope, const gnode_var_t *var) {
    if (!var || !var->expr || var->expr->tag != NODE_POSTFIX_EXPR || scope->count == QUERY_ALIASES) return false;
    const gnode_postfix_expr_t *path = (const gnode_postfix_expr_t *)var->expr;
    if (base_variable(path) != scope->row || gnode_array_size(path->list) != 1) return false;
    const char *component = member(path, 0);
    if (!component) return false;
    scope->aliases[scope->count++] = (query_alias){var, component, false};
    return true;
}

static bool field(query_scope *scope, const gnode_t *node, query_field *out) {
    if (!node || node->tag != NODE_POSTFIX_EXPR) return false;
    const gnode_postfix_expr_t *path = (const gnode_postfix_expr_t *)node;
    const gnode_var_t *base = base_variable(path);
    if (!base) return false;
    if (base == scope->row && gnode_array_size(path->list) == 2) {
        *out = (query_field){member(path, 0), member(path, 1)};
        return out->component && out->key;
    }
    if (gnode_array_size(path->list) != 1) return false;
    for (size_t i = 0; i < scope->count; ++i) {
        if (scope->aliases[i].variable != base) continue;
        scope->aliases[i].used = true;
        *out = (query_field){scope->aliases[i].component, member(path, 0)};
        return out->key != NULL;
    }
    return false;
}

static int operand(query_scope *scope, const gnode_t *node, char *out, size_t capacity) {
    query_field rhs;
    if (field(scope, node, &rhs)) return snprintf(out, capacity, "%s.%s", rhs.component, rhs.key);
    if (!node || node->tag != NODE_LITERAL_EXPR) return -1;
    const gnode_literal_expr_t *literal = (const gnode_literal_expr_t *)node;
    if (literal->type != LITERAL_FLOAT && literal->type != LITERAL_INT) return -1;
    // The left operand is required to be a floating point field at bind time.
    double number = literal->type == LITERAL_FLOAT ? literal->value.d : (double)literal->value.n64;
    uint64_t bits;
    memcpy(&bits, &number, sizeof(bits));
    return snprintf(out, capacity, "#%016" PRIx64, bits);
}

// '?' is the only control-flow instruction. It can guard all the stores
// in this row, so no jumping, reordering or speculative writes are needed.
static int instruction(query_scope *scope, const gnode_t *node, bool condition, char *out, size_t capacity) {
    if (!node || node->tag != NODE_BINARY_EXPR) return -1;
    const gnode_binary_expr_t *binary = (const gnode_binary_expr_t *)node;
    query_field dst, lhs;
    const char *op = NULL;
    int prefix;
    if (condition) {
        switch (binary->op) {
            case TOK_OP_LESS: op = "<"; break;
            case TOK_OP_LESS_EQUAL: op = "<="; break;
            case TOK_OP_GREATER: op = ">"; break;
            case TOK_OP_GREATER_EQUAL: op = ">="; break;
            case TOK_OP_ISEQUAL: op = "=="; break;
            case TOK_OP_ISNOTEQUAL: op = "!="; break;
            default: return -1;
        }
        if (!field(scope, binary->left, &lhs)) return -1;
        prefix = snprintf(out, capacity, ";? %s.%s %s ", lhs.component, lhs.key, op);
    } else {
        if (binary->op != TOK_OP_ASSIGN || !field(scope, binary->left, &dst) || !binary->right) return -1;
        if (field(scope, binary->right, &lhs))
            return snprintf(out, capacity, ";%s.%s %s.%s", dst.component, dst.key, lhs.component, lhs.key);
        if (binary->right->tag != NODE_BINARY_EXPR) return -1;
        binary = (const gnode_binary_expr_t *)binary->right;
        switch (binary->op) {
            case TOK_OP_ADD: op = "+"; break;
            case TOK_OP_SUB: op = "-"; break;
            case TOK_OP_MUL: op = "*"; break;
            default: return -1;
        }
        if (!field(scope, binary->left, &lhs)) return -1;
        prefix = snprintf(out, capacity, ";%s.%s %s.%s %s ", dst.component, dst.key, lhs.component, lhs.key, op);
    }
    if (prefix <= 0 || (size_t)prefix >= capacity) return -1;
    int length = operand(scope, binary->right, out + prefix, capacity - (size_t)prefix);
    if (length <= 0 || (size_t)length >= capacity - (size_t)prefix) return -1;
    return prefix + length;
}

static bool eligible(const gnode_loop_stmt_t *loop) {
    const gnode_function_decl_t *fn = (const gnode_function_decl_t *)loop->base.decl;
    if (!fn || fn->base.tag != NODE_FUNCTION_DECL || fn->is_async || !fn->block ||
        !fn->identifier || strcmp(fn->identifier, "update")) return false;
    const gnode_t *owner = fn->base.decl;
    if (!owner || owner->tag != NODE_CLASS_DECL || !annotated(owner, "system")) return false;
    if (!loop->expr || loop->expr->tag != NODE_IDENTIFIER_EXPR || !loop->stmt || loop->stmt->tag != NODE_COMPOUND_STAT) return false;
    const gnode_identifier_expr_t *id = (const gnode_identifier_expr_t *)loop->expr;
    if (id->location.type != LOCATION_CLASS_IVAR_SAME || !id->symbol || id->symbol->tag != NODE_VARIABLE) return false;
    const gnode_var_t *query = (const gnode_var_t *)id->symbol;
    if (query->base.decl != owner || !query->vdecl || !annotated(&query->vdecl->base, "query")) return false;
    // Never consume an outer iterator or a nested/conditional traversal.
    for (size_t i = 0; i < gnode_array_size(fn->block->stmts); ++i)
        if (gnode_array_get(fn->block->stmts, i) == &loop->base) return true;
    return false;
}

char *gravity_query_program(const gnode_loop_stmt_t *loop) {
    if (!eligible(loop)) return NULL;
    query_scope scope = {0};
    scope.row = variable(loop->cond);
    if (!scope.row) return NULL;
    gnode_r *body = ((gnode_compound_stmt_t *)loop->stmt)->stmts;
    if (!gnode_array_size(body) || gnode_array_size(body) > QUERY_ALIASES + QUERY_STORES) return NULL;
    char *result = mem_alloc(NULL, QUERY_BYTES);
    if (!result) return NULL;
    result[0] = '1';
    size_t used = 1, start = 0;
    while (start < gnode_array_size(body)) {
        const gnode_t *item = gnode_array_get(body, start);
        if (item->tag != NODE_VARIABLE_DECL) break;
        if (!bind_alias(&scope, variable(item))) goto fallback;
        ++start;
    }
    if (start + 1 == gnode_array_size(body)) {
        const gnode_t *item = gnode_array_get(body, start);
        if (item->tag == NODE_FLOW_STAT && item->token.type == TOK_KEY_IF) {
            const gnode_flow_stmt_t *branch = (const gnode_flow_stmt_t *)item;
            if (branch->elsestmt || !branch->stmt || branch->stmt->tag != NODE_COMPOUND_STAT) goto fallback;
            int n = instruction(&scope, branch->cond, true, result + used, QUERY_BYTES - used);
            if (n <= 0 || (size_t)n >= QUERY_BYTES - used) goto fallback;
            used += (size_t)n;
            body = ((gnode_compound_stmt_t *)branch->stmt)->stmts;
            start = 0;
        }
    }
    if (gnode_array_size(body) <= start || gnode_array_size(body) - start > QUERY_STORES) goto fallback;
    for (size_t i = start; i < gnode_array_size(body); ++i) {
        int n = instruction(&scope, gnode_array_get(body, i), false, result + used, QUERY_BYTES - used);
        if (n <= 0 || (size_t)n >= QUERY_BYTES - used) goto fallback;
        used += (size_t)n;
    }
    for (size_t i = 0; i < scope.count; ++i) if (!scope.aliases[i].used) goto fallback;
    return result;
fallback:
    mem_free(result);
    return NULL;
}
