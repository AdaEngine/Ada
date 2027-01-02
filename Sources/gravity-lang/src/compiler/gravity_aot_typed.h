#ifndef GRAVITY_AOT_TYPED_H
#define GRAVITY_AOT_TYPED_H

#include "gravity_aot_internal.h"
#include "../shared/gravity_value.h"
#include <inttypes.h>
#include <string.h>

/* Instruction ordinals name immutable values. A binding changes only after
 * its RHS is complete. A slot alone never proves the identity of a read. */
typedef enum { GA_UNKNOWN, GA_INT64, GA_DOUBLE, GA_BOOLEAN } ga_kind;
typedef struct { ga_kind kind; unsigned id; } ga_value;
typedef struct {
    emitter *output;
    unsigned next;
    gnode_var_t *symbols[MAX_LOCALS];
    ga_value values[MAX_LOCALS];
} ga_program;

static const char *ga_kind_name(ga_kind kind) {
    static const char *names[] = {"Unknown", "Int", "Float", "Bool"};
    return names[kind];
}

static ga_kind ga_annotation(gnode_var_t *var) {
    if (var->annotation_type) {
        for (ga_kind k = GA_INT64; k <= GA_BOOLEAN; ++k)
            if (!strcmp(var->annotation_type, ga_kind_name(k))) return k;
    }
    return GA_UNKNOWN;
}

static ga_value ga_instruction(ga_program *p, const char *op, ga_kind kind, uint64_t a, int64_t b) {
    if (p->output) {
        ga_put(p->output, "%s[\"%s\",\"%s\",%" PRIu64, p->next ? "," : "", op, ga_kind_name(kind), a);
        if (b >= 0) ga_put(p->output, ",%" PRId64, b);
        ga_put(p->output, "]");
    }
    return (ga_value){kind, p->next++};
}

static gnode_var_t *ga_resolve_local(ga_program *p, gnode_t *node) {
    if (!node || node->tag != NODE_IDENTIFIER_EXPR) return NULL;
    gnode_identifier_expr_t *id = (gnode_identifier_expr_t *)node;
    if (id->location.type != LOCATION_LOCAL || !id->symbol || id->symbol->tag != NODE_VARIABLE) return NULL;
    gnode_var_t *var = (gnode_var_t *)id->symbol;
    return var->index < MAX_LOCALS && p->symbols[var->index] == var ? var : NULL;
}

static ga_value ga_scalar_expression(ga_program *p, gnode_t *node) {
    const ga_value unknown = {0};
    if (!node) return unknown;
    switch (node->tag) {
        case NODE_IDENTIFIER_EXPR: {
            gnode_var_t *var = ga_resolve_local(p, node);
            return var ? p->values[var->index] : unknown;
        }
        case NODE_KEYWORD_EXPR:
            if (node->token.type != TOK_KEY_TRUE && node->token.type != TOK_KEY_FALSE) return unknown;
            return ga_instruction(p, "const", GA_BOOLEAN, node->token.type == TOK_KEY_TRUE, -1);
        case NODE_LITERAL_EXPR: {
            gnode_literal_expr_t *v = (gnode_literal_expr_t *)node;
            if (v->type == LITERAL_INT) return ga_instruction(p, "const", GA_INT64, (uint64_t)v->value.n64, -1);
            if (v->type == LITERAL_BOOL) return ga_instruction(p, "const", GA_BOOLEAN, !!v->value.n64, -1);
            if (v->type != LITERAL_FLOAT || !gravity_aot_finite(v->value.d)) return unknown;
            double number = v->value.d;
            uint64_t bits;
            memcpy(&bits, &number, sizeof(bits));
            return ga_instruction(p, "const", GA_DOUBLE, bits, -1);
        }
        case NODE_UNARY_EXPR: {
            gnode_unary_expr_t *u = (gnode_unary_expr_t *)node;
            ga_value v = ga_scalar_expression(p, u->expr);
            if (!v.kind) return unknown;
            if (v.kind == GA_BOOLEAN)
                return u->op == TOK_OP_NOT ? ga_instruction(p, "not", v.kind, v.id, -1) : unknown;
            if (u->op == TOK_OP_ADD) return v;
            return u->op == TOK_OP_SUB ? ga_instruction(p, "neg", v.kind, v.id, -1) : unknown;
        }
        case NODE_BINARY_EXPR: {
            gnode_binary_expr_t *expr = (gnode_binary_expr_t *)node;
            const char *op;
            bool comparison = false, logical = false;
            switch (expr->op) {
                case TOK_OP_ADD: op = "add"; break;
                case TOK_OP_SUB: op = "sub"; break;
                case TOK_OP_MUL: op = "mul"; break;
                case TOK_OP_LESS: op = "lt"; comparison = true; break;
                case TOK_OP_LESS_EQUAL: op = "le"; comparison = true; break;
                case TOK_OP_GREATER: op = "gt"; comparison = true; break;
                case TOK_OP_GREATER_EQUAL: op = "ge"; comparison = true; break;
                case TOK_OP_ISEQUAL: op = "eq"; comparison = true; break;
                case TOK_OP_ISNOTEQUAL: op = "ne"; comparison = true; break;
                case TOK_OP_AND: op = "and"; logical = true; break;
                case TOK_OP_OR: op = "or"; logical = true; break;
                default: return unknown;
            }
            ga_value a = ga_scalar_expression(p, expr->left);
            ga_value b = ga_scalar_expression(p, expr->right);
            if (!a.kind || !b.kind) return unknown;
            if (logical || a.kind == GA_BOOLEAN || b.kind == GA_BOOLEAN) {
                if (a.kind != GA_BOOLEAN || b.kind != GA_BOOLEAN) return unknown;
                if (!logical && expr->op != TOK_OP_ISEQUAL && expr->op != TOK_OP_ISNOTEQUAL) return unknown;
            } else if (a.kind != b.kind) {
                if (a.kind == GA_INT64) a = ga_instruction(p, "sitofp", GA_DOUBLE, a.id, -1);
                else b = ga_instruction(p, "sitofp", GA_DOUBLE, b.id, -1);
            }
            return ga_instruction(p, op, comparison ? GA_BOOLEAN : a.kind, a.id, b.id);
        }
        default: return unknown;
    }
}

static const char *ga_scalar_program(gnode_function_decl_t *f, ga_program *p, ga_kind *result) {
    size_t params = gnode_array_size(f->params);
    if (params < 2) return "no parameters";
    for (size_t i = 1; i < params; ++i) {
        gnode_var_t *var = (gnode_var_t *)gnode_array_get(f->params, i);
        ga_kind kind = ga_annotation(var);
        if (!kind || var->index >= MAX_LOCALS) return "requires plain scalar parameters";
        p->symbols[var->index] = var;
        p->values[var->index] = ga_instruction(p, "arg", kind, i - 1, -1);
    }
    size_t count = gnode_array_size(f->block->stmts);
    for (size_t i = 0; i < count; ++i) {
        gnode_t *stmt = gnode_array_get(f->block->stmts, i);
        if (!stmt) return "missing statement";
        if (stmt->tag == NODE_JUMP_STAT && stmt->token.type == TOK_KEY_RETURN && i + 1 == count) {
            ga_value v = ga_scalar_expression(p, ((gnode_jump_stmt_t *)stmt)->expr);
            if (!v.kind) return "unsupported return expression";
            ga_instruction(p, "return", v.kind, v.id, -1);
            *result = v.kind;
            return NULL;
        }
        gnode_var_t *var;
        ga_value value;
        if (stmt->tag == NODE_VARIABLE_DECL) {
            gnode_variable_decl_t *decl = (gnode_variable_decl_t *)stmt;
            if (gnode_array_size(decl->base.annotations) || gnode_array_size(decl->decls) != 1)
                return "requires a single plain local";
            var = (gnode_var_t *)gnode_array_get(decl->decls, 0);
            if (var->iscomputed || !var->expr || var->index >= MAX_LOCALS || p->symbols[var->index])
                return "requires initialized local";
            value = ga_scalar_expression(p, var->expr);
            if (!value.kind || (var->annotation_type && ga_annotation(var) != value.kind))
                return "unproved local type";
            p->symbols[var->index] = var;
        } else if (stmt->tag == NODE_BINARY_EXPR && ((gnode_binary_expr_t *)stmt)->op == TOK_OP_ASSIGN) {
            gnode_binary_expr_t *assign = (gnode_binary_expr_t *)stmt;
            var = ga_resolve_local(p, assign->left);
            if (!var || var->index < params) return "requires local assignment";
            value = ga_scalar_expression(p, assign->right);
            if (value.kind != p->values[var->index].kind) return "local type changes";
        } else return "requires straight-line locals and one return";
        p->values[var->index] = ga_instruction(p, "bind", value.kind, value.id, var->index);
    }
    return "missing return";
}

/* Prove the whole function before serializing any definitions. */
static ga_kind ga_typed_function(emitter *e, size_t index) {
    gnode_function_decl_t *f = e->function;
    ga_program program = {0};
    ga_kind result = GA_UNKNOWN;
    const char *reason = e->owner ? "method" : f->is_async ? "async" :
        ga_slot_accessor((gnode_t *)f) ? "lifetime accessor" : ga_scalar_program(f, &program, &result);
    FILE *module = e->out;
    e->out = e->ir;
    ga_put(e, "{\"index\":%zu,\"name\":\"%s\",\"arity\":%zu,\"line\":%u,"
              "\"selected\":%s,\"reason\":\"%s\",\"params\":[",
           index, f->identifier, gnode_array_size(f->params) - 1, (unsigned)f->base.token.lineno,
           reason ? "false" : "true", reason ? reason : "scalar computation");
    for (size_t i = 1; i < gnode_array_size(f->params); ++i) {
        gnode_var_t *v = (gnode_var_t *)gnode_array_get(f->params, i);
        ga_put(e, "%s\"%s\"", i == 1 ? "" : ",", ga_kind_name(ga_annotation(v)));
    }
    ga_put(e, "],\"result\":\"%s\",\"ops\":[", ga_kind_name(result));
    if (!reason) {
        program = (ga_program){.output = e};
        if (ga_scalar_program(f, &program, &result))
            ga_fail(e, (gnode_t *)f, "inconsistent scalar definitions");
    }
    ga_put(e, "]}\n");
    e->out = module;
    return result;
}

static const char *ga_c_kind(ga_kind kind) {
    return kind == GA_DOUBLE ? "double" : "int64_t";
}

static void ga_typed_call(emitter *e, size_t index, ga_kind result) {
    gnode_r *params = e->function->params;
    ga_put(e, "extern %s %s_scalar_%zu(", ga_c_kind(result), e->prefix, index);
    for (size_t i = 1; i < gnode_array_size(params); ++i) {
        gnode_var_t *v = (gnode_var_t *)gnode_array_get(params, i);
        ga_put(e, "%s%s", i == 1 ? "" : ",", ga_c_kind(ga_annotation(v)));
    }
    ga_put(e, ");\nif (");
    for (size_t i = 1; i < gnode_array_size(params); ++i) {
        gnode_var_t *v = (gnode_var_t *)gnode_array_get(params, i);
        ga_kind k = ga_annotation(v);
        const char *tag = k == GA_DOUBLE ? "FLOAT" : k == GA_BOOLEAN ? "BOOL" : "INT";
        ga_put(e, "%sv%u.kind==GRAVITY_AOT_%s", i == 1 ? "" : " && ", v->index, tag);
        if (k == GA_BOOLEAN) ga_put(e, " && (uint64_t)v%u.integer<=1", v->index);
    }
    const char *box = result == GA_DOUBLE ? "float" : result == GA_BOOLEAN ? "bool" : "int";
    ga_put(e, ") {\nresult=gravity_aot_%s(%s_scalar_%zu(", box, e->prefix, index);
    for (size_t i = 1; i < gnode_array_size(params); ++i) {
        gnode_var_t *v = (gnode_var_t *)gnode_array_get(params, i);
        ga_put(e, "%sv%u.%s", i == 1 ? "" : ",", v->index, ga_annotation(v) == GA_DOUBLE ? "floating" : "integer");
    }
    ga_put(e, "));\ngoto ga_exit;\n}\n");
}

#endif
