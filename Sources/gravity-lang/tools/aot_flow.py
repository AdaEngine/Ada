"""Structured scalar control flow shared by the Windows LLVM and C companions."""

KINDS = ("Int", "Float", "Bool")
LOOPS = ("while", "closed", "half")
COMPARE = ("lt", "le", "gt", "ge", "eq", "ne")


def check(ok):
    if not ok:
        raise ValueError("Invalid typed control flow")


def verify_flow(fn, functions):
    """Match structured edges and allow reads only from dominating definitions."""
    params = fn["params"]
    check(params and all(t in KINDS for t in params) and fn["result"] in KINDS)
    ops = fn["ops"]
    check(isinstance(ops, list) and len(ops) > len(params))
    scopes = []
    calls = []
    slots = {}
    values = {}
    stopped = False
    for i, record in enumerate(ops):
        check(isinstance(record, list) and len(record) in (3, 4))
        op, kind, a, *tail = record
        check(isinstance(op, str) and all(type(v) is int and v >= 0 for v in record[2:]))
        b = tail[0] if tail else None
        check(kind in (*KINDS, "Unknown"))
        check(not stopped or op in ("else", "end", "endloop"))
        if i < len(params):
            check(record == ["arg", params[i], i])
            slots[i] = kind
            continue
        if op in ("begin", "pass", "call"):
            check(b is not None)
            if op == "begin":
                check(kind == "Unknown" and a < len(functions) and functions[a]["selected"])
                calls.append((i, a, []))
            else:
                check(calls and calls[-1][0] == b)
                _, target, arguments = calls[-1]
                if op == "pass":
                    check(values.get(a) == kind)
                    arguments.append(kind)
                else:
                    check(a == target and arguments == functions[a]["params"] and kind == functions[a]["result"])
                    calls.pop()
                    values[i] = kind
            continue
        if op == "read":
            check(b is None and slots.get(a) == kind)
            values[i] = kind
        elif op == "const":
            check(b is None and kind in KINDS and a < (2 if kind == "Bool" else 1 << 64))
            check(kind != "Float" or ((a >> 52) & 2047) != 2047)
            values[i] = kind
        elif op in ("neg", "not", "sitofp"):
            check(
                b is None
                and (op, values.get(a), kind)
                in (
                    ("neg", "Int", "Int"),
                    ("neg", "Float", "Float"),
                    ("not", "Bool", "Bool"),
                    ("sitofp", "Int", "Float"),
                )
            )
            values[i] = kind
        elif op in ("add", "sub", "mul", "and", "or", *COMPARE):
            t = values.get(a)
            check(t is not None and t == values.get(b))
            if op in COMPARE:
                check(kind == "Bool" and (t != "Bool" or op in ("eq", "ne")))
            else:
                check(kind == t and (t == "Bool") == (op in ("and", "or")))
            values[i] = kind
        else:
            check(not calls)
            check(not scopes or scopes[-1][0] != "while" or op == "test")
            if op == "local":
                check(b is None and values.get(a) == kind)
                slots[i] = kind
            elif op == "store":
                check(slots.get(a) == values.get(b) == kind)
            elif op == "return":
                check(b is None and values.get(a) == kind == fn["result"])
                stopped = True
            elif op in ("closed", "half"):
                check(kind == "Int" and values.get(a) == values.get(b) == "Int")
                scopes.append(("loop", slots.copy(), values.copy(), False))
                slots[i] = "Int"
            else:
                check(kind == "Unknown" and b is None and (a == 0 or op in ("if", "test")))
                if op in ("while", "if"):
                    check(op == "while" or a in values)
                    scopes.append((op, slots.copy(), values.copy(), False))
                elif op == "test":
                    check(scopes and scopes[-1][0] == "while" and a in values)
                    scopes[-1] = ("loop", *scopes[-1][1:])
                elif op in ("break", "continue"):
                    check(any(scope[0] == "loop" for scope in scopes))
                    stopped = True
                else:
                    check(scopes and (scopes[-1][0], op) in (("if", "else"), ("else", "end"), ("loop", "endloop")))
                    _, slots, values, then_stopped = scopes.pop()
                    if op == "else":
                        scopes.append(("else", slots.copy(), values.copy(), stopped))
                    stopped = stopped and then_stopped
    check(stopped and not scopes and not calls)


def select_calls(functions, policy):
    """Leaf-only expansion bounds both nesting and growth across the module."""
    dependencies = {}
    sites = {}
    for fn in functions:
        if not fn["selected"]:
            continue
        index = fn["index"]
        dependencies[index] = set()
        fn["calls"] = []
        if not fn.get("flow"):
            continue
        verify_flow(fn, functions)
        for i, record in enumerate(fn["ops"]):
            if record[0] != "call":
                continue
            target, begin = record[2:]
            dependencies[index].add(target)
            site = dict(
                instruction=i, target=target, name=functions[target]["name"], line=fn["ops"][begin][3], inlined=False
            )
            fn["calls"].append(site)
            sites.setdefault(target, []).append(site)
    # Reject cycles even if an incompatible producer claimed the SCC was selected.
    ready = set()
    while len(ready) < len(dependencies):
        batch = {i for i, deps in dependencies.items() if i not in ready and deps <= ready}
        check(batch)
        ready.update(batch)
    inline = set()
    for target, uses in sites.items():
        ops = functions[target]["ops"]
        if policy == "off":
            reason = "disabled"
        elif dependencies[target] or any(op[0] in LOOPS for op in ops):
            reason = "non-leaf or loop"
        elif len(ops) > 32 or len(ops) * len(uses) > 128:
            reason = "growth limit"
        else:
            inline.add(target)
            reason = "small leaf"
        for site in uses:
            site.update(inlined=target in inline, reason=reason)
    return inline


def signature(fn, module, llvm):
    def ty(k):
        return "double" if k == "Float" else "i64" if llvm else "int64_t"

    args = ["ptr %ctx" if llvm else "void *ctx"] if fn.get("flow") else []
    args.extend(f"{ty(t)} {'%' if llvm else ''}p{i}" for i, t in enumerate(fn["params"]))
    return f"{ty(fn['result'])} {'@' if llvm else ''}{module}_scalar_{fn['index']}({', '.join(args)})"


SERVICES = {
    "tick": ("i32", "ptr"),
    "enter": ("i32", "ptr", "ptr"),
    "leave": ("i32", "ptr", "ptr"),
    "range": ("ptr", "ptr", "i64", "i64", "i32"),
    "next": ("i32", "ptr", "ptr", "state", "item"),
}


def declarations(module, llvm):
    c_types = {"ptr": "void *", "i64": "int64_t", "i32": "int", "state": "uint64_t *", "item": "int64_t *"}
    result = []
    for op, (ret, *args) in SERVICES.items():
        if llvm:
            kinds = ["ptr" if a in ("state", "item") else a for a in args]
            result.append(f"declare {ret} @{module}_flow_{op}({','.join(kinds)})")
        else:
            kinds = ["void **" if j and op in ("enter", "leave") else c_types[a] for j, a in enumerate(args)]
            result.append(f"{c_types[ret]} {module}_flow_{op}({','.join(kinds)});")
    return result


class FlowBody:
    """Emit the same block edges in both languages. Allocate slots once at entry."""

    def __init__(self, module, functions, llvm, constant, expression):
        self.module = module
        self.functions = functions
        self.llvm = llvm
        self.constant = constant
        self.expression = expression
        self.prefix = "%" if llvm else ""
        self.ctx = self.prefix + "ctx"
        self.header = []
        self.lines = []
        self.live = True
        self.targets = set()

    def ty(self, kind):
        if kind == "Float":
            return "double"
        if self.llvm:
            return "i1" if kind == "Bool" else "i64"
        return "int64_t"

    def emit(self, line):
        self.lines.append("    " + line)

    def label(self, name):
        self.live = name in self.targets
        if self.live:
            self.lines.append(name + (":" if self.llvm else ": ;"))

    def jump(self, name):
        if self.live:
            self.targets.add(name)
            self.emit(f"br label %{name}" if self.llvm else f"goto {name};")
            self.live = False

    def branch(self, test, yes, no):
        self.targets.update((yes, no))
        self.emit(
            f"br i1 {test}, label %{yes}, label %{no}" if self.llvm else f"if ({test}) goto {yes}; else goto {no};"
        )
        self.live = False

    def assign(self, name, ty, expr):
        if self.llvm:
            self.emit(f"{name} = {expr}")
        else:
            self.emit(f"{ty} {name} = {expr}; (void){name};")

    def alloc(self, name, ty):
        self.header.append(f"    {name} = alloca {ty}" if self.llvm else f"    {ty} {name}; (void)&{name};")

    def store(self, name, ty, value):
        self.emit(f"store {ty} {value}, ptr {name}" if self.llvm else f"{name} = {value};")

    def addr(self, name):
        return name if self.llvm else "&" + name

    def guard(self, key, op, args):
        value = self.prefix + op + str(key)
        ret = SERVICES[op][0]
        self.assign(
            value,
            "void *" if ret == "ptr" else "int",
            self.invoke(ret, self.module + "_flow_" + op, [("ptr", self.ctx), *args]),
        )
        good = op + "ok" + str(key)
        test = value
        if self.llvm:
            test = value + "valid"
            limit = "null" if ret == "ptr" else "-1" if op == "next" else "0"
            self.emit(f"{test} = icmp ne {ret} {value}, {limit}")
        elif op == "next":
            test += " >= 0"
        self.branch(test, good, "fail")
        self.label(good)
        return value

    def invoke(self, ret, name, args):
        if self.llvm:
            return f"call {ret} @{name}(" + ", ".join(f"{t} {v}" for t, v in args) + ")"
        return name + "(" + ", ".join(v for _, v in args) + ")"

    def render(self, fn):
        llvm, prefix = self.llvm, self.prefix
        ops = fn["ops"]
        vals, args, branches, loops = {}, {}, [], []
        ret = self.ty("Int" if fn["result"] == "Bool" else fn["result"])
        if not llvm:
            self.emit("(void)ctx;")
        for i, (op, kind, a, *tail) in enumerate(ops):
            t = f"{prefix}t{i}"
            slot = f"{prefix}s{i}"
            ty = self.ty(kind)
            if op in ("arg", "local", "closed", "half"):
                self.alloc(slot, ty)
            if op in ("arg", "local"):
                if op == "arg":
                    v = f"{prefix}p{a}"
                    if llvm and kind == "Bool":
                        self.emit(f"{t} = trunc i64 {v} to i1")
                        v = t
                else:
                    v = vals[a]
                self.store(slot, ty, v)
            elif op == "store":
                self.store(f"{prefix}s{a}", ty, vals[tail[0]])
            elif op == "read":
                src = f"{prefix}s{a}"
                self.assign(t, ty, f"load {ty}, ptr {src}" if llvm else src)
                vals[i] = t
            elif op == "const":
                vals[i] = self.constant(kind, a, llvm)
            elif op in ("if", "test"):
                test = vals[a]
                cond = ops[a][1]
                if llvm and cond != "Bool":
                    compare = f"fcmp une double {test}, 0.0" if cond == "Float" else f"icmp ne i64 {test}, 0"
                    self.emit(f"{t} = {compare}")
                    test = t
                if op == "if":
                    branches.append((f"otherwise{i}", f"merge{i}"))
                    no = branches[-1][0]
                else:
                    no = loops[-1][1]
                self.branch(test, f"body{i}", no)
                self.label(f"body{i}")
            elif op == "else":
                self.jump(branches[-1][1])
                self.label(branches[-1][0])
            elif op == "end":
                _, end = branches.pop()
                self.jump(end)
                self.label(end)
            elif op in LOOPS:
                head, done = f"head{i}", f"done{i}"
                loops.append((head, done))
                if op != "while":
                    state = f"{prefix}state{i}"
                    self.alloc(state, "i64" if llvm else "uint64_t")
                    self.store(state, "i64", "0")
                    span = self.guard(
                        i, "range", [("i64", vals[a]), ("i64", vals[tail[0]]), ("i32", str(int(op == "closed")))]
                    )
                self.jump(head)
                self.label(head)
                if op == "while":
                    self.guard(i, "tick", [])
                else:
                    more = self.guard(i, "next", [("ptr", span), ("ptr", self.addr(state)), ("ptr", self.addr(slot))])
                    if llvm:
                        self.emit(f"{t} = icmp ne i32 {more}, 0")
                        more = t
                    self.branch(more, f"body{i}", done)
                    self.label(f"body{i}")
            elif op in ("endloop", "break", "continue"):
                self.jump(loops[-1][int(op == "break")])
                if op == "endloop":
                    self.label(loops.pop()[1])
            elif op == "begin":
                args[i] = []
            elif op == "pass":
                v = vals[a]
                if llvm and kind == "Bool":
                    self.emit(f"{t} = zext i1 {v} to i64")
                    v, ty = t, "i64"
                args[tail[0]].append((ty, v))
            elif op == "call":
                saved = f"{prefix}saved{i}"
                self.alloc(saved, "ptr" if llvm else "void *")
                arguments = args.pop(tail[0])
                if self.functions[a].get("flow"):
                    arguments.insert(0, ("ptr", self.ctx))
                self.guard(i, "enter", [("ptr", self.addr(saved))])
                result = "i64" if llvm and kind == "Bool" else ty
                self.assign(t, result, self.invoke(result, f"{self.module}_scalar_{a}", arguments))
                self.guard(i, "leave", [("ptr", self.addr(saved))])
                if llvm and kind == "Bool":
                    self.emit(f"{t}bool = trunc i64 {t} to i1")
                    t += "bool"
                vals[i] = t
            elif op == "return":
                v = vals[a]
                if llvm and kind == "Bool":
                    self.emit(f"{t} = zext i1 {v} to i64")
                    v = t
                self.emit(f"ret {ret} {v}" if llvm else f"return {v};")
                self.live = False
            else:
                self.assign(t, ty, self.expression(op, ops[a][1], [vals[j] for j in (a, *tail)]))
                vals[i] = t
        check(not self.live)
        if "fail" in self.targets:
            self.label("fail")
            zero = "0.0" if ret == "double" else "0"
            self.emit(f"ret {ret} {zero}" if llvm else "return 0;")
        start = ("define " if llvm else "") + signature(fn, self.module, llvm)
        return "\n".join([start + " {", *self.header, *self.lines, "}", ""])


def companions(module, functions, policy, llvm, straight, constant, expression):
    inline = select_calls(functions, policy)
    selected = [fn for fn in functions if fn["selected"]]
    result = declarations(module, llvm) if any(f.get("flow") for f in selected) else []
    if not llvm:
        result.extend(signature(fn, module, False) + ";" for fn in selected)
    for fn in selected:
        if fn.get("flow"):
            body = FlowBody(module, functions, llvm, constant, expression).render(fn)
        else:
            body = straight(fn, module, llvm)
        expand = fn["index"] in inline
        if llvm:
            body = body.replace(") {", ") alwaysinline {" if expand else ") noinline {", 1)
        else:
            body = ("__attribute__((always_inline)) " if expand else "__attribute__((noinline)) ") + body
        result.append(body)
    return result
