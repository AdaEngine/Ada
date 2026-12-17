# Studio scrolling stops early and indicators do not accept pointer drags

- **Result**: in-contract

## Reproduction

The Windows standalone Studio at main revision 8b60e1a33 is affected. In a disposable copy of the user's project, open Sources/Config.ada with visible source reference counts and roll the wheel over the code or gutter. The editor remains at the first page. In a synthetic 220-line document without reference labels, the wheel can reach the last line, but dragging the visible scrollbar selects source text.

Existing Studio control requirements say a scrollable panel must reach its final content. The user also requested that every visible thumb support dragging.

## Causes

Text editor reconciliation always reveals the caret, including updates driven by reference and caret overlay placement. That restores the previous caret viewport after wheel input. Reference buttons also claim wheel hit tests without handling the input. The indicators participate only in drawing, so presses reach the content behind them.

In the shared ScrollView, an outer viewport claims wheel events before checking nested scroll views. Discrete wheel packets accumulate overshoot, delaying reversal at an end. LazyVStack schedules layout after measuring new row heights without invalidating the cached measurement that bounds the parent scroll range.

## Regression coverage

Exercise an annotated source editor through reconciliation, wheel routing through a reference button, selection during thumb drag, both thumb axes, nested wheel fallback, immediate reversal at the end, and a lazy list whose measured rows differ from their estimate.
