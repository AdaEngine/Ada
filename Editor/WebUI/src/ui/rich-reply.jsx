import React, { useEffect, useState } from "react";
import { currentLanguage, t } from "../localization.js";
import { decodeFences } from "../a2ui.js";
import { blocks, destination, previewTree } from "../reply-format.js";
import { file } from "../documents.js";
import { studio } from "./state.js";
import { storeTitle, storeCurrent } from "../store-replies.js";
import { Icon } from "./controls.jsx";
import {
  catalogEntry,
  catalogIDFor,
  exactEntry,
  readCatalogMedia,
} from "../quest-store.js";
import "../rich-reply.css";

export function Link({ href, children }) {
  const url = destination(href);
  return url ? (
    <a
      href={url}
      target="_blank"
      rel="noopener noreferrer"
      referrerPolicy="no-referrer"
    >
      {children}
    </a>
  ) : (
    <>{children}</>
  );
}

function Missing({ alt }) {
  return (
    <span className="missing-media" role="status">
      {t("Preview unavailable for {0}", alt)}
    </span>
  );
}

export function StoreMedia({ entry }) {
  const [url, setURL] = useState();
  const audio = entry.path.endsWith(".wav");
  useEffect(() => {
    if (entry.path.endsWith(".glb")) {
      setURL(
        "./playground/store-previews/" + catalogIDFor(entry).hash + ".webp",
      );
      return;
    }
    const controller = new AbortController();
    const signal = controller.signal;
    setURL(undefined);
    readCatalogMedia(entry, signal)
      .then((data) => {
        if (audio) return "data:audio/wav;base64," + data;
        if (entry.path.endsWith(".png")) return "data:image/png;base64," + data;
      })
      .then(
        (value) => {
          if (!signal.aborted) setURL(value || null);
        },
        () => {
          if (!signal.aborted) setURL(null);
        },
      );
    return () => controller.abort();
  }, [entry]);
  if (url === undefined)
    return (
      <span className="media-status" role="status">
        {t("Loading preview…")}
      </span>
    );
  if (!url) return <Missing alt={entry.role} />;
  if (audio)
    return (
      <audio
        controls
        preload="none"
        aria-label={entry.title}
        src={url}
        onError={() => setURL(null)}
      />
    );
  return <img alt={entry.title} src={url} onError={() => setURL(null)} />;
}

function Picture({ src, alt }) {
  const [failed, setFailed] = useState(null);
  if (src.startsWith("store:")) {
    const entry = catalogEntry(src.slice(6));
    return entry && !entry.path.endsWith(".wav") ? (
      <StoreMedia key={entry.path} entry={entry} />
    ) : (
      <Missing alt={alt} />
    );
  }
  const path = src.replace(/^@res:\/\//, "Assets/");
  const ext = /^Assets\/[^\\?#]+\.(png|jpe?g|webp)$/i
    .exec(path)?.[1]
    ?.toLowerCase();
  const data =
    ext &&
    !path.split("/").includes("..") &&
    studio.document &&
    file(studio.snapshot, path)?.data;
  if (
    !data ||
    data.length > 8 * 1024 * 1024 ||
    failed === data ||
    !/^[A-Za-z0-9+/]+=*$/.test(data)
  )
    return <Missing alt={alt} />;
  return (
    <img
      alt={alt}
      src={"data:image/" + (ext === "jpg" ? "jpeg" : ext) + ";base64," + data}
      loading="lazy"
      onError={() => setFailed(data)}
    />
  );
}

function preview(nodes) {
  return nodes.map((node, i) => {
    if (typeof node === "string") return node;
    if (node.tag === "img")
      return <Picture key={i} src={node.src} alt={node.alt} />;
    if (node.tag === "a")
      return (
        <Link key={i} href={node.href}>
          {preview(node.children)}
        </Link>
      );
    if (node.tag === "br") return <br key={i} />;
    return React.createElement(node.tag, { key: i }, preview(node.children));
  });
}

function inline(text, interactive, depth = 0) {
  if (depth > 3 || text.length > 32000) return text;
  const pieces = [];
  let start = 0;
  const tokens =
    /`([^`\n]+)`|(!?)\[([^\]\n]{1,320})\]\(([^()\s]{1,2048})\)|\*\*([^*\n]+)\*\*|__([^_\n]+)__|\*([^*\n]+)\*|(?<!\w)_([^_\n]+)_(?!\w)|~~([^~\n]+)~~/gu;
  for (const match of text.matchAll(tokens)) {
    const [whole, code, img, label, url, strong, bold, em, italic, strike] =
      match;
    const key = match.index;
    pieces.push(text.slice(start, key));
    if (code) pieces.push(<code key={key}>{code}</code>);
    else if (img)
      pieces.push(
        interactive ? <Picture key={key} src={url} alt={label} /> : whole,
      );
    else if (url)
      pieces.push(
        <Link key={key} href={url}>
          {label}
        </Link>,
      );
    else
      pieces.push(
        React.createElement(
          strike ? "del" : strong || bold ? "strong" : "em",
          { key },
          inline(
            strike || strong || bold || em || italic,
            interactive,
            depth + 1,
          ),
        ),
      );
    start = key + whole.length;
  }
  pieces.push(text.slice(start));
  return pieces;
}

function Table({ block, interactive }) {
  const { headers, rows, align } = block;
  return (
    <div
      className="reply-table"
      tabIndex={0}
      role="region"
      aria-label={headers.join(", ")}
    >
      <table>
        <thead>
          <tr>
            {headers.map((value, i) => (
              <th scope="col" key={i}>
                {inline(value, interactive)}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {rows.map((row, j) => (
            <tr key={j}>
              {row.map((value, i) => (
                <td key={i} style={{ textAlign: align[i] }}>
                  {inline(value, interactive)}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

export function Markdown({ text = "", interactive = false }) {
  return (
    <MarkdownContent
      text={text}
      interactive={interactive}
      files={interactive ? studio.snapshot?.files : undefined}
      language={currentLanguage()}
    />
  );
}

// Project images and translated fallback labels can change without rewriting a reply.
const MarkdownContent = React.memo(function MarkdownContent({
  text,
  interactive,
}) {
  const parsed = blocks(interactive ? decodeFences(text, true).prose : text);
  return (
    <div className="markdown">
      {parsed.map((block, i) => {
        const Tag = block.type;
        if (Tag === "table")
          return <Table key={i} block={block} interactive={interactive} />;
        if (Tag === "ol" || Tag === "ul")
          return (
            <Tag key={i} start={block.start > 1 ? block.start : undefined}>
              {block.items.map((item, k) => (
                <li key={k}>{inline(item, interactive)}</li>
              ))}
            </Tag>
          );
        if (Tag === "preview" && interactive) {
          const nodes = previewTree(block.text);
          if (nodes)
            return (
              <div className="reply-preview" key={i}>
                {preview(nodes)}
              </div>
            );
        }
        if (Tag === "code" || Tag === "preview")
          return (
            <pre key={i}>
              <code>{block.text}</code>
            </pre>
          );
        return <Tag key={i}>{inline(block.text, interactive)}</Tag>;
      })}
    </div>
  );
});

export function CopyReply({ text }) {
  const [status, setStatus] = useState("");
  return (
    <button
      type="button"
      className="button reply-copy"
      onClick={async () => {
        try {
          await navigator.clipboard.writeText(text);
          setStatus(t("Copied"));
        } catch {
          setStatus(t("Copy failed"));
        }
      }}
      onBlur={() => setStatus("")}
    >
      {status || t("Copy Markdown")}
    </button>
  );
}

export function StoreReply({ reply }) {
  const [expanded, expand] = useState(false);
  if (!Array.isArray(reply?.entries) || reply.entries.length > 20) return null;
  const entries = reply.entries.map(exactEntry).filter(Boolean);
  const current = storeCurrent(studio, reply);
  function status(entry) {
    if (!reply.committed) return t("Found");
    if (!reply.imported?.includes?.(entry.path)) return t("Skipped");
    return reply.referenced?.includes?.(entry.role)
      ? t("Referenced in scene")
      : t("Imported");
  }
  return (
    <div className="store-reply">
      {entries.length > 0 && (
        <ul className="store-list">
          {entries.slice(0, expanded ? entries.length : 3).map((entry) => {
            const audio = entry.path.endsWith(".wav");
            return (
              <li key={entry.path} className={audio ? "store-audio" : ""}>
                {!audio && (
                  <div className="store-thumb">
                    <StoreMedia entry={entry} />
                  </div>
                )}
                <div>
                  <strong>{storeTitle(entry)}</strong>
                  <Link
                    href={
                      "https://store.adaengine.org/store/assets/" +
                      entry.storeID
                    }
                  >
                    {entry.author.replace(" (CC0 mirror)", "")} ·{" "}
                    {entry.license.replace("CC0-1.0", "CC0")}{" "}
                    <Icon name="link" size={13} />
                  </Link>
                  {reply.committed && <small>{status(entry)}</small>}
                </div>
                {audio && <StoreMedia entry={entry} />}
              </li>
            );
          })}
        </ul>
      )}
      <div className="store-summary">
        <small>
          {t(
            "Showing {0} of {1} found",
            expanded ? entries.length : Math.min(3, entries.length),
            entries.length,
          )}
        </small>
        {entries.length > 3 && (
          <button
            className="button"
            type="button"
            aria-expanded={expanded}
            onClick={() => expand(!expanded)}
          >
            {expanded ? t("Show fewer") : t("Show all")}
          </button>
        )}
      </div>
      {!current && reply.committed && (
        <p className="field-error">
          {t("This result is from an earlier project state.")}
        </p>
      )}
      {Array.isArray(reply.missing) && reply.missing.length > 0 && (
        <p className="field-error">
          {t(
            "Unavailable: {0}. Ask to retry or pick a replacement.",
            reply.missing.slice(0, 20).join(", "),
          )}
        </p>
      )}
      {Array.isArray(reply.generated) && reply.generated.length > 0 && (
        <small>
          {t("Generated: {0}", reply.generated.slice(0, 20).join(", "))}
        </small>
      )}
    </div>
  );
}
