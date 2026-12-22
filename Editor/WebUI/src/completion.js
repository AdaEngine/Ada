import { Facet, StateEffect, StateField, Prec } from "@codemirror/state";
import { EditorView, keymap, showTooltip } from "@codemirror/view";
import { isolateHistory } from "@codemirror/commands";
import { currentLanguage } from "./localization.js";

const provider = Facet.define({ combine: (values) => values[0] });
function suggestions(state, explicit) {
  const { main, ranges } = state.selection;
  if (state.readOnly || !main.empty || ranges.length !== 1) return null;
  return state.facet(provider).suggest(state, explicit);
}
const select = StateEffect.define();
export const activeSuggestions = StateField.define({
  create: () => null,
  update(active, tr) {
    const { main, ranges } = tr.newSelection;
    if (
      tr.state.readOnly ||
      !main.empty ||
      ranges.length !== 1 ||
      tr.reconfigured
    )
      return null;
    for (const effect of tr.effects) if (effect.is(select)) return effect.value;
    if (
      tr.docChanged &&
      tr.isUserEvent("input.type") &&
      !tr.isUserEvent("input.type.compose")
    ) {
      return suggestions(tr.state, false);
    }
    return tr.docChanged || tr.selection ? null : active;
  },
  provide: (field) =>
    showTooltip.from(field, (active) =>
      active ? { pos: active.from, create: menu } : null,
    ),
});

function set(view, value) {
  view.dispatch({ effects: select.of(value) });
  return true;
}
function apply(view, index) {
  const active = view.state.field(activeSuggestions);
  if (!active || view.composing || view.state.readOnly) return false;
  const { from, to, items } = active;
  const { insert } = items[index ?? active.index];
  view.dispatch({
    changes: { from, to, insert },
    selection: {
      anchor:
        from +
        insert.length -
        (insert.endsWith("()") &&
        !items[index ?? active.index].signature.startsWith("()")
          ? 1
          : 0),
    },
    annotations: isolateHistory.of("full"),
    userEvent: "input.complete",
    scrollIntoView: true,
  });
  view.focus();
  return true;
}

function menu(view) {
  const dom = document.createElement("div"),
    list = document.createElement("div"),
    hint = document.createElement("p");
  dom.className = "source-completion";
  list.setAttribute("role", "listbox");
  list.setAttribute("aria-label", view.state.facet(provider).name);
  hint.setAttribute("aria-live", "polite");
  dom.append(list, hint);
  let last;
  function render() {
    const active = view.state.field(activeSuggestions);
    if (!active || active === last) return;
    if (last?.items !== active.items) {
      list.replaceChildren();
      active.items.forEach((item, index) => {
        const row = document.createElement("button"),
          signature = document.createElement("small");
        row.type = "button";
        row.tabIndex = -1;
        row.setAttribute("role", "option");
        row.textContent = item.name;
        signature.textContent = item.signature;
        row.append(signature);
        row.onmousedown = (e) => e.preventDefault();
        row.onclick = () => apply(view, index);
        list.append(row);
      });
    }
    last = active;
    const item = active.items[active.index];
    hint.textContent = item[currentLanguage() === "ru" ? "ru" : "en"];
    for (const [i, row] of Array.from(list.children).entries()) {
      row.setAttribute("aria-selected", String(i === active.index));
    }
    const selected = list.children[active.index];
    view.requestMeasure({
      read: () => [
        selected.offsetTop,
        selected.offsetHeight,
        list.clientHeight,
        list.scrollTop,
      ],
      write: ([top, height, visible, scroll]) => {
        if (top < scroll) list.scrollTop = top;
        else if (top + height > scroll + visible)
          list.scrollTop = top + height - visible;
      },
    });
  }
  render();
  return { dom, update: render };
}

function move(delta) {
  return (view) => {
    const active = view.state.field(activeSuggestions);
    if (!active || view.composing) return false;
    return set(view, {
      ...active,
      index: (active.index + delta + active.items.length) % active.items.length,
    });
  };
}
function close(view) {
  return !!view.state.field(activeSuggestions) && set(view, null);
}
export function completionExtension(name, suggest) {
  return [
    provider.of({ name, suggest }),
    activeSuggestions,
    EditorView.domEventHandlers({
      blur(_event, view) {
        close(view);
        return false;
      },
      compositionstart(_event, view) {
        close(view);
        return false;
      },
    }),
    Prec.highest(
      keymap.of([
        {
          key: "Ctrl-Space",
          run: (view) => {
            if (
              view.composing ||
              view.state.readOnly ||
              !view.state.selection.main.empty
            )
              return false;
            return set(view, suggestions(view.state, true));
          },
        },
        { key: "ArrowDown", run: move(1) },
        { key: "ArrowUp", run: move(-1) },
        { key: "Escape", run: close },
        { key: "Tab", run: (view) => apply(view) },
        { key: "Enter", run: (view) => apply(view) },
      ]),
    ),
  ];
}
