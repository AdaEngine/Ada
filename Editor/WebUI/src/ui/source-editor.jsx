import React, { useEffect, useRef } from "react";
import {
  EditorSelection,
  EditorState,
  Compartment,
  StateEffect,
  StateField,
} from "@codemirror/state";
import {
  Decoration,
  EditorView,
  WidgetType,
  lineNumbers,
  highlightActiveLine,
  highlightActiveLineGutter,
  drawSelection,
  tooltips,
  keymap,
} from "@codemirror/view";
import { defaultKeymap, indentWithTab } from "@codemirror/commands";
import { searchKeymap, highlightSelectionMatches } from "@codemirror/search";
import {
  bracketMatching,
  indentOnInput,
  indentUnit,
  syntaxHighlighting,
  HighlightStyle,
} from "@codemirror/language";
import { tags } from "@lezer/highlight";
import { adaScript } from "../adascript.js";
import { api } from "../../assets/agent-contract.json";
import { completionExtension } from "../completion.js";
import "./completion.css";
import { studio } from "./state.js";
import { currentLanguage } from "../localization.js";
import { mapTextSelection, textChanges } from "../collab/text-session.js";
import {
  editorLanguageExtensions,
  refreshEditorLanguage,
} from "../editor-language.js";

const adaCompletions = completionExtension("AdaScript", (state, explicit) => {
  const pos = state.selection.main.head;
  const [provider] = state.languageDataAt("studioSuggestions", pos);
  return provider?.(state.doc.toString(), pos, explicit, api) ?? null;
});

const setPeerCarets = StateEffect.define();
const peerCarets = StateField.define({
  create: () => Decoration.none,
  update(decorations, transaction) {
    for (const effect of transaction.effects)
      if (effect.is(setPeerCarets)) return effect.value;
    return decorations.map(transaction.changes);
  },
  provide: (field) => EditorView.decorations.from(field),
});

class PeerCaret extends WidgetType {
  constructor(peers) {
    super();
    this.peers = peers;
  }

  eq(other) {
    return (
      this.peers.length === other.peers.length &&
      this.peers.every(
        ({ name, color }, index) =>
          name === other.peers[index].name &&
          color === other.peers[index].color,
      )
    );
  }

  toDOM(view) {
    const { ownerDocument } = view.dom;
    const caret = ownerDocument.createElement("span");
    caret.className = "cm-text-peer-caret";
    caret.setAttribute("aria-hidden", "true");
    caret.style.setProperty("--peer-color", this.peers[0].color);
    const names = ownerDocument.createElement("span");
    names.className = "cm-text-peer-names";
    for (const { name, color } of this.peers) {
      const label = ownerDocument.createElement("span");
      label.style.backgroundColor = color;
      label.textContent = name;
      names.append(label);
    }
    caret.append(names);
    return caret;
  }
}

function decorateCarets(carets, length) {
  const decorations = [];
  const heads = new Map();
  for (const caret of carets) {
    const { anchor, head, color } = caret;
    const from = Math.min(anchor, head);
    const to = Math.max(anchor, head);
    if (from < 0 || to > length) continue;
    if (to > from)
      decorations.push(
        Decoration.mark({
          class: "cm-text-peer-selection",
          attributes: { style: `--peer-color: ${color}` },
        }).range(from, to),
      );
    const at = heads.get(head);
    if (at) at.push(caret);
    else heads.set(head, [caret]);
  }
  for (const [head, peers] of heads)
    decorations.push(
      Decoration.widget({ widget: new PeerCaret(peers), side: -1 }).range(head),
    );
  return Decoration.set(decorations, true);
}

function publishCaret(editor, path) {
  const shared = studio.collab?.sharedText(path);
  if (shared && shared.text !== editor.state.doc.toString()) return;
  const { anchor, head } = editor.state.selection.main;
  studio.collab?.session?.setTextCaret(
    path,
    editor.hasFocus ? { anchor, head } : null,
  );
}

function applySharedText(editor, text, applying, previous, current) {
  const before = editor.state.doc.toString();
  const changes = textChanges(before, text);
  if (!changes.length) return;
  let selection;
  if (
    previous?.editingProjection?.text === before &&
    current?.editingProjection?.text === text
  ) {
    const mapped = editor.state.selection.ranges.map((range) =>
      mapTextSelection(previous, current, range),
    );
    if (mapped.every(Boolean))
      selection = EditorSelection.create(
        mapped.map(({ anchor, head }) => EditorSelection.range(anchor, head)),
        editor.state.selection.mainIndex,
      );
  }
  applying.current = true;
  try {
    editor.dispatch({ changes, selection });
  } finally {
    applying.current = false;
  }
}

const colors = HighlightStyle.define([
  { tag: tags.keyword, color: "#c8a0ff" },
  { tag: tags.string, color: "#a5d6a7" },
  { tag: tags.number, color: "#e8bb85" },
  { tag: tags.comment, color: "#7d8a9a", fontStyle: "italic" },
  { tag: tags.meta, color: "#f0cc8d" },
  { tag: tags.typeName, color: "#82cecf" },
  { tag: tags.definition(tags.variableName), color: "#8fc8ff" },
  { tag: tags.bool, color: "#edacb9" },
]);

export function SourceEditor({
  text,
  path,
  identity,
  editingProjection,
  readOnly = false,
}) {
  const host = useRef(),
    view = useRef(),
    applying = useRef(false),
    language = useRef(new Compartment()),
    access = useRef(new Compartment()),
    renderedCarets = useRef(null),
    renderedProjection = useRef(null);
  const locale = currentLanguage();
  const session = studio.collab?.session;
  useEffect(() => {
    const editor = new EditorView({
      parent: host.current,
      state: EditorState.create({
        doc: text,
        extensions: [
          language.current.of(editorLanguageExtensions()),
          access.current.of(EditorState.readOnly.of(readOnly)),
          peerCarets,
          lineNumbers(),
          highlightActiveLine(),
          highlightActiveLineGutter(),
          drawSelection(),
          bracketMatching(),
          indentOnInput(),
          indentUnit.of("  "),
          highlightSelectionMatches(),
          adaScript,
          path?.toLowerCase().endsWith(".ada")
            ? [tooltips({ parent: document.body }), adaCompletions]
            : [],
          syntaxHighlighting(colors),
          keymap.of([
            {
              key: "Mod-z",
              run: () => {
                studio.undo();
                return true;
              },
            },
            {
              key: "Mod-Shift-z",
              run: () => {
                studio.redo();
                return true;
              },
            },
            {
              key: "Mod-y",
              run: () => {
                studio.redo();
                return true;
              },
            },
            ...searchKeymap,
            indentWithTab,
            ...defaultKeymap,
          ]),
          EditorView.theme(
            {
              "&": { height: "100%", background: "#101319", color: "#d6dce5" },
              ".cm-scroller": {
                overflow: "auto",
                fontFamily: "'Cascadia Code', Consolas, monospace",
                fontSize: "13px",
                lineHeight: "1.8",
              },
              ".cm-content": { padding: "20px 0" },
              ".cm-line": { padding: "0 24px 0 16px" },
              ".cm-gutters": {
                background: "#101319",
                color: "#626d7d",
                border: "none",
                padding: "0 8px 0 12px",
              },
              ".cm-activeLine, .cm-activeLineGutter": {
                background: "#ffffff05",
              },
              ".cm-cursor": { borderLeftColor: "#bcb3ff" },
              "&.cm-focused .cm-selectionBackground, .cm-selectionBackground": {
                background: "#554d875c",
              },
              ".cm-panels": { background: "#1a1f27", color: "#d6dce5" },
              ".cm-searchMatch": { background: "#b2925144" },
              ".cm-text-peer-selection": {
                background:
                  "color-mix(in srgb, var(--peer-color) 25%, transparent)",
              },
              ".cm-text-peer-caret": {
                position: "relative",
                pointerEvents: "none",
              },
              ".cm-text-peer-caret::before": {
                content: '""',
                position: "absolute",
                top: ".12em",
                height: "1.1em",
                borderLeft: "2px solid var(--peer-color)",
              },
              ".cm-text-peer-names": {
                position: "absolute",
                display: "inline-flex",
                bottom: "100%",
                gap: "2px",
                whiteSpace: "nowrap",
                zIndex: "2",
                font: ".85em/1.3 sans-serif",
                color: "#101319",
              },
              ".cm-text-peer-names span": {
                borderRadius: "3px",
                padding: "1px 4px",
              },
            },
            { dark: true },
          ),
          EditorView.updateListener.of((update) => {
            const selection = update.state.selection.main;
            studio.latestCodeSelection = update.state.sliceDoc(
              selection.from,
              selection.to,
            );
            if (update.docChanged && !applying.current) {
              const changes = [];
              update.changes.iterChanges(
                (from, to, _newFrom, _newTo, insert) => {
                  changes.push({ from, to, insert: insert.toString() });
                },
              );
              studio.action(() => {
                const accepted = studio.writeCode(
                  update.state.doc.toString(),
                  path,
                  changes,
                  {
                    ...renderedProjection.current,
                    startingText: update.startState.doc.toString(),
                  },
                );
                const current = studio.collab?.sharedText(path);
                if (
                  accepted !== false &&
                  (!current || current.text === update.state.doc.toString())
                ) {
                  renderedProjection.current = current;
                  publishCaret(update.view, path);
                } else {
                  queueMicrotask(() => {
                    if (view.current !== update.view) return;
                    const current = studio.collab?.sharedText(path);
                    applySharedText(
                      update.view,
                      current?.text ?? update.startState.doc.toString(),
                      applying,
                      renderedProjection.current,
                      current,
                    );
                    renderedProjection.current = current;
                  });
                }
              });
            } else if (
              update.selectionSet ||
              update.focusChanged ||
              update.docChanged
            ) {
              publishCaret(update.view, path);
            }
          }),
        ],
      }),
    });
    view.current = editor;
    return () => {
      view.current = null;
      renderedCarets.current = null;
      renderedProjection.current = null;
      editor.destroy();
    };
  }, [path]);
  useEffect(() => {
    const editor = view.current;
    if (!editor) return;
    const current = { identity, editingProjection };
    applySharedText(
      editor,
      text,
      applying,
      renderedProjection.current,
      current,
    );
    renderedProjection.current = current;
  }, [text, identity, editingProjection]);
  useEffect(() => {
    view.current?.dispatch({
      effects: access.current.reconfigure(EditorState.readOnly.of(readOnly)),
    });
  }, [readOnly, path]);
  useEffect(() => {
    if (view.current) refreshEditorLanguage(view.current, language.current);
  }, [locale]);
  useEffect(() => () => session?.setTextCaret(path, null), [session, path]);
  useEffect(() => {
    const editor = view.current;
    if (!editor) return;
    if (editor.hasFocus) publishCaret(editor, path);
    const carets = session?.textCarets(path) ?? [];
    const key = carets.length ? JSON.stringify(carets) : "";
    const doc = editor.state.doc;
    const previous = renderedCarets.current;
    if (previous?.key === key && (!key || previous.doc === doc)) return;
    renderedCarets.current = { key, doc };
    editor.dispatch({
      effects: setPeerCarets.of(decorateCarets(carets, doc.length)),
    });
  });
  return <div ref={host} className="source-editor" />;
}
