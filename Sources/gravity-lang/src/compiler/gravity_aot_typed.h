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
typedef struct { ga_kind result; bool flow; const char *reason; } ga_proof;
typedef struct {
    emitter *module;
    ga_proof *proof;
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
            if (!var) return unknown;
            ga_value v = p->values[var->index];
            return p->module ? ga_instruction(p, "read", v.kind, v.id, -1) : v;
        }
        case NODE_POSTFIX_EXPR: {
            if (!p->module) return unknown;
            gnode_postfix_expr_t *post = (gnode_postfix_expr_t *)node;
            if (gnode_array_size(post->list) != 1 || !post->id || post->id->tag != NODE_IDENTIFIER_EXPR)
                return unknown;
            gnode_postfix_subexpr_t *call = (gnode_postfix_subexpr_t *)gnode_array_get(post->list, 0);
            if (call->base.tag != NODE_CALL_EXPR || call->argnames || call->site) return unknown;
            gnode_t *symbol = ((gnode_identifier_expr_t *)post->id)->symbol;
            size_t target = 0;
            while (target < gnode_array_size(p->module->functions) &&
                   gnode_array_get(p->module->functions, target) != symbol) ++target;
            if (target == gnode_array_size(p->module->functions) || !p->proof[target].result) return unknown;
            gnode_function_decl_t *callee = (gnode_function_decl_t *)symbol;
            size_t count = gnode_array_size(call->args);
            if (count + 1 != gnode_array_size(callee->params)) return unknown;
            unsigned first = ga_instruction(p, "begin", GA_UNKNOWN, target, node->token.lineno).id;
            for (size_t i = 0; i < count; ++i) {
                ga_value arg = ga_scalar_expression(p, gnode_array_get(call->args, i));
                gnode_var_t *param = (gnode_var_t *)gnode_array_get(callee->params, i + 1);
                if (!arg.kind || arg.kind != ga_annotation(param)) return unknown;
                ga_instruction(p, "pass", arg.kind, arg.id, first);
            }
            return ga_instruction(p, "call", p->proof[target].result, target, first);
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

/* Structured commands have implicit targets at their matching delimiters.
 * A local's storage is named by its declaration instruction, never by its
 * (reusable) Gravity slot. Reads and writes are explicit on each path. */
typedef enum { GA_REJECT, GA_FALLS, GA_STOPS } ga_exit_kind;

static ga_exit_kind ga_flow_stmt(ga_program *p, gnode_t *n, unsigned loops, ga_kind *result) {
    if (!n) return GA_REJECT;
    switch (n->tag) {
        case NODE_EMPTY_STAT: return GA_FALLS;
        case NODE_COMPOUND_STAT: {
            gnode_r *stmts = ((gnode_compound_stmt_t *)n)->stmts;
            for (size_t i = 0; i < gnode_array_size(stmts); ++i) {
                ga_exit_kind exit = ga_flow_stmt(p, gnode_array_get(stmts, i), loops, result);
                if (exit != GA_FALLS) return exit;
            }
            return GA_FALLS;
        }
        case NODE_VARIABLE_DECL: {
            gnode_variable_decl_t *decl = (gnode_variable_decl_t *)n;
            if (gnode_array_size(decl->base.annotations) || gnode_array_size(decl->decls) != 1) return GA_REJECT;
            gnode_var_t *v = (gnode_var_t *)gnode_array_get(decl->decls, 0);
            if (v->iscomputed || !v->expr || v->index >= MAX_LOCALS) return GA_REJECT;
            ga_value init = ga_scalar_expression(p, v->expr);
            if (!init.kind || (v->annotation_type && ga_annotation(v) != init.kind)) return GA_REJECT;
            p->symbols[v->index] = v;
            p->values[v->index] = ga_instruction(p, "local", init.kind, init.id, -1);
            return GA_FALLS;
        }
        case NODE_BINARY_EXPR: {
            gnode_binary_expr_t *a = (gnode_binary_expr_t *)n;
            if (a->op != TOK_OP_ASSIGN) return GA_REJECT;
            gnode_var_t *v = ga_resolve_local(p, a->left);
            if (!v) return GA_REJECT;
            ga_value rhs = ga_scalar_expression(p, a->right);
            ga_value dest = p->values[v->index];
            if (!rhs.kind || dest.kind != rhs.kind) return GA_REJECT;
            ga_instruction(p, "store", rhs.kind, dest.id, rhs.id);
            return GA_FALLS;
        }
        case NODE_FLOW_STAT: {
            if (n->token.type != TOK_KEY_IF) return GA_REJECT;
            gnode_flow_stmt_t *branch = (gnode_flow_stmt_t *)n;
            ga_value cond = ga_scalar_expression(p, branch->cond);
            if (!cond.kind) return GA_REJECT;
            ga_instruction(p, "if", GA_UNKNOWN, cond.id, -1);
            ga_exit_kind yes = ga_flow_stmt(p, branch->stmt, loops, result);
            ga_instruction(p, "else", GA_UNKNOWN, 0, -1);
            ga_exit_kind no = branch->elsestmt ? ga_flow_stmt(p, branch->elsestmt, loops, result) : GA_FALLS;
            ga_instruction(p, "end", GA_UNKNOWN, 0, -1);
            if (!yes || !no) return GA_REJECT;
            return yes == GA_STOPS && no == GA_STOPS ? GA_STOPS : GA_FALLS;
        }
        case NODE_LOOP_STAT: {
            gnode_loop_stmt_t *loop = (gnode_loop_stmt_t *)n;
            if (n->token.type == TOK_KEY_WHILE) {
                ga_instruction(p, "while", GA_UNKNOWN, 0, -1);
                ga_value cond = ga_scalar_expression(p, loop->cond);
                if (!cond.kind) return GA_REJECT;
                ga_instruction(p, "test", GA_UNKNOWN, cond.id, -1);
            } else if (n->token.type == TOK_KEY_FOR) {
                if (!loop->expr || loop->expr->tag != NODE_BINARY_EXPR ||
                    !loop->cond || loop->cond->tag != NODE_VARIABLE_DECL) return GA_REJECT;
                gnode_binary_expr_t *r = (gnode_binary_expr_t *)loop->expr;
                if (r->op != TOK_OP_RANGE_INCLUDED && r->op != TOK_OP_RANGE_EXCLUDED) return GA_REJECT;
                gnode_r *decls = ((gnode_variable_decl_t *)loop->cond)->decls;
                if (gnode_array_size(decls) != 1) return GA_REJECT;
                gnode_var_t *v = (gnode_var_t *)gnode_array_get(decls, 0);
                if (v->index >= MAX_LOCALS || (v->annotation_type && ga_annotation(v) != GA_INT64)) return GA_REJECT;
                ga_value start = ga_scalar_expression(p, r->left);
                ga_value end = ga_scalar_expression(p, r->right);
                if (start.kind != GA_INT64 || end.kind != GA_INT64) return GA_REJECT;
                p->symbols[v->index] = v;
                p->values[v->index] = ga_instruction(p, r->op == TOK_OP_RANGE_INCLUDED ? "closed" : "half",
                                                     GA_INT64, start.id, end.id);
            } else return GA_REJECT;
            if (!ga_flow_stmt(p, loop->stmt, loops + 1, result)) return GA_REJECT;
            ga_instruction(p, "endloop", GA_UNKNOWN, 0, -1);
            return GA_FALLS;
        }
        case NODE_JUMP_STAT: {
            if (n->token.type == TOK_KEY_RETURN) {
                ga_value v = ga_scalar_expression(p, ((gnode_jump_stmt_t *)n)->expr);
                if (!v.kind || (*result && *result != v.kind)) return GA_REJECT;
                *result = v.kind;
                ga_instruction(p, "return", v.kind, v.id, -1);
            } else if (loops && (n->token.type == TOK_KEY_BREAK || n->token.type == TOK_KEY_CONTINUE)) {
                ga_instruction(p, n->token.type == TOK_KEY_BREAK ? "break" : "continue", GA_UNKNOWN, 0, -1);
            } else return GA_REJECT;
            return GA_STOPS;
        }
        default: return GA_REJECT;
    }
}

static ga_kind ga_flow_program(emitter *e, ga_proof *proof, gnode_function_decl_t *f, bool write) {
    ga_program p = {.output = write ? e : NULL, .module = e, .proof = proof};
    if (gnode_array_size(f->params) < 2) return GA_UNKNOWN;
    for (size_t i = 1; i < gnode_array_size(f->params); ++i) {
        gnode_var_t *v = (gnode_var_t *)gnode_array_get(f->params, i);
        ga_kind kind = ga_annotation(v);
        if (!kind || v->index >= MAX_LOCALS) return GA_UNKNOWN;
        p.symbols[v->index] = v;
        p.values[v->index] = ga_instruction(&p, "arg", kind, i - 1, -1);
    }
    ga_kind result = GA_UNKNOWN;
    return ga_flow_stmt(&p, (gnode_t *)f->block, 0, &result) == GA_STOPS ? result : GA_UNKNOWN;
}

/* Only depend on completed proofs. Forward references converge; cycles and
 * any caller depending on an unproved result stay on the ordinary path. */
static ga_proof *ga_prove_module(emitter *e) {
    size_t count = gnode_array_size(e->functions);
    ga_proof *proof = calloc(count ? count : 1, sizeof(*proof));
    if (!proof) { ga_fail(e, NULL, "cannot allocate native type proofs"); return NULL; }
    for (size_t i = 0; i < count; ++i) {
        gnode_function_decl_t *f = (gnode_function_decl_t *)gnode_array_get(e->functions, i);
        ga_program program = {0};
        proof[i].reason = ga_function_owner(e,f) ? "method" : f->is_async ? "async" :
            ga_slot_accessor((gnode_t *)f) ? "lifetime accessor" : NULL;
        if (proof[i].reason) continue;
        proof[i].reason = ga_scalar_program(f, &program, &proof[i].result);
        proof[i].flow = proof[i].reason != NULL;
    }
    bool changed;
    do {
        changed = false;
        for (size_t i = 0; i < count; ++i) {
            if (!proof[i].flow || proof[i].result) continue;
            gnode_function_decl_t *f = (gnode_function_decl_t *)gnode_array_get(e->functions, i);
            proof[i].result = ga_flow_program(e, proof, f, false);
            if (proof[i].result) { proof[i].reason = NULL; changed = true; }
            else proof[i].reason = "unproved flow, scalar types or direct callees";
        }
    } while (changed);
    return proof;
}

/* Keep runtime layouts and range/limit behavior in the checked C module.
 * Companions see opaque pointers only. */
static void ga_flow_runtime(emitter *e) {
    ga_put(e, "int %s_flow_tick(void *raw) {return gravity_aot_tick((gravity_aot_context*)raw);}\n"
              "int %s_flow_enter(void *raw,void **saved) {\n"
              "gravity_aot_context *ctx=raw;\n"
              "if(ctx->depth>=ctx->max_depth || !gravity_aot_tick(ctx)){gravity_aot_error(ctx,GRAVITY_AOT_LIMIT);return 0;}\n"
              "++ctx->depth;*saved=ctx->callbacks;return 1;}\n"
              "int %s_flow_leave(void *raw,void **saved) {gravity_aot_context *ctx=raw;\n"
              "ctx->callbacks=*saved;--ctx->depth;return !ctx->error;}\n",
           e->prefix,e->prefix,e->prefix);
    ga_put(e, "void *%s_flow_range(void *raw,int64_t a,int64_t b,int closed) {\n"
              "gravity_aot_context *ctx=raw;gravity_aot_value r=gravity_aot_range_new(ctx,gravity_aot_int(a),gravity_aot_int(b),closed);\n"
              "return ctx->error?NULL:r.range;}\n"
              "int %s_flow_next(void *raw,void *range,uint64_t *state,int64_t *item) {\n"
              "gravity_aot_context *ctx=raw;gravity_aot_value r={0},v={0};r.kind=GRAVITY_AOT_RANGE;r.range=range;\n"
              "if(!gravity_aot_tick(ctx))return -1;\n"
              "int result=gravity_aot_next(ctx,r,state,&v);if(result>0)*item=v.integer;return result;}\n",
           e->prefix,e->prefix);
}

static ga_kind ga_typed_function(emitter *e, size_t index, ga_proof *proof) {
    gnode_function_decl_t *f = e->function;
    const char *reason = proof[index].reason;
    ga_kind result = proof[index].result;
    FILE *module = e->out;
    e->out = e->ir;
    ga_put(e, "{\"index\":%zu,\"name\":\"%s\",\"arity\":%zu,\"line\":%u,"
              "\"selected\":%s,\"reason\":\"%s\",\"params\":[",
           index, f->identifier, gnode_array_size(f->params) - 1, (unsigned)f->base.token.lineno,
           reason ? "false" : "true", reason ? reason : proof[index].flow ? "typed flow" : "scalar computation");
    for (size_t i = 1; i < gnode_array_size(f->params); ++i) {
        gnode_var_t *v = (gnode_var_t *)gnode_array_get(f->params, i);
        ga_put(e, "%s\"%s\"", i == 1 ? "" : ",", ga_kind_name(ga_annotation(v)));
    }
    ga_put(e, "],\"result\":\"%s\",\"ops\":[", ga_kind_name(result));
    if (result && proof[index].flow) {
        if (ga_flow_program(e, proof, f, true) != result)
            ga_fail(e, (gnode_t *)f, "inconsistent control flow");
    } else if (result) {
        ga_program program = {.output = e};
        if (ga_scalar_program(f, &program, &result))
            ga_fail(e, (gnode_t *)f, "inconsistent scalar definitions");
    }
    ga_put(e, "],\"flow\":%s}\n", result && proof[index].flow ? "true" : "false");
    e->out = module;
    return result;
}

static const char *ga_c_kind(ga_kind kind) {
    return kind == GA_DOUBLE ? "double" : "int64_t";
}

static void ga_typed_call(emitter *e, size_t index, ga_kind result, bool flow) {
    gnode_r *params = e->function->params;
    ga_put(e, "extern %s %s_scalar_%zu(", ga_c_kind(result), e->prefix, index);
    if (flow) ga_put(e, "void *,");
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
    if (flow) ga_put(e, "ctx,");
    for (size_t i = 1; i < gnode_array_size(params); ++i) {
        gnode_var_t *v = (gnode_var_t *)gnode_array_get(params, i);
        ga_put(e, "%sv%u.%s", i == 1 ? "" : ",", v->index, ga_annotation(v) == GA_DOUBLE ? "floating" : "integer");
    }
    ga_put(e, "));\ngoto ga_exit;\n}\n");
}

#endif
