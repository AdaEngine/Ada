# AdaScript source contract

```text
group        = "#if" condition newline body ("#elseif" condition newline body)* ("#else" newline body)? "#endif"
condition    = conjunction ("||" conjunction)*
conjunction  = unary ("&&" unary)*
unary        = "!" unary | "(" condition ")" | flag | "os(" platform ")" | "available(" requirement ")"
requirement  = subject "," version "," "*"
predicate    = "#os(" platform ")" | "#available(" requirement ")"
attribute    = "@available(" requirement ")" | "@deprecated" [ "(" arguments ")" ]
arguments    = one or both of message and renamed, each a labelled nonempty string
```

Whitespace between tokens follows AdaScript conventions. Directive lines can be indented and end in a line comment. The final line may end at EOF. The runtime condition shorthand is `if` followed by a single predicate and a block. General Boolean expressions use ordinary AdaScript parentheses. See [the approved contract](../spec.md#functional-requirements) for version subjects, wildcard behavior, availability proofs and diagnostic severity.

The project build object accepts `"adaScriptDefines": ["DEMO"]`. Named targets retain their own values. The effective inputs apply to the entire selected module, including restored dependencies.
