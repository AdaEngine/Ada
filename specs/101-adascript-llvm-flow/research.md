# Existing contract
Range creation uses the host allocator even for an empty range. Iteration tests consume fuel. Calls check depth before fuel. Inlining preserves these effects. Direct scalar bodies from 100 need no context when they contain neither loops nor calls. Real call instructions in the off control distinguish inlining from control-flow selection.
