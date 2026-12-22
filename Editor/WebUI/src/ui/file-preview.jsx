import React, { useEffect, useMemo, useRef, useState } from "react";
import { t, currentLanguage } from "../localization.js";
import { bytes, decode, download } from "../platform.js";
import { file, startupScenePath } from "../documents.js";
import { excerpt, fileKind } from "../project-files.js";
import { audioSummary, audioURL, imageURL } from "../thumbnails.js";
import { modelThumbnail } from "./model-renderer.js";
import { studio } from "./state.js";
import { Button, Icon } from "./controls.jsx";

export const fileIcon = (path) =>
  ({
    scene: "image",
    image: "image",
    audio: "music",
    model: "cube",
    text: "code",
  })[fileKind(path)] ?? "file";

// From the base64 length: decoding a large file on every render is slow.
export const byteLength = (data) =>
  Math.floor((data.length * 3) / 4) -
  (data.endsWith("==") ? 2 : data.endsWith("=") ? 1 : 0);

export function fileSize(data) {
  const size = byteLength(data);
  const format = (value) =>
    value.toLocaleString(currentLanguage(), {
      minimumFractionDigits: 1,
      maximumFractionDigits: 1,
    });
  return size < 1024 * 1024
    ? t("{0} KB", format(size / 1024))
    : t("{0} MB", format(size / 1024 / 1024));
}

/** True once the element has been on screen, so previews are made lazily. */
function useSeen(ref) {
  const [seen, setSeen] = useState(false);
  useEffect(() => {
    if (seen) return;
    if (typeof IntersectionObserver === "undefined") return setSeen(true);
    const observer = new IntersectionObserver((entries) => {
      if (entries.some((entry) => entry.isIntersecting)) setSeen(true);
    });
    observer.observe(ref.current);
    return () => observer.disconnect();
  }, [seen]);
  return seen;
}

function useAudio(data, wanted) {
  const [summary, setSummary] = useState(null);
  useEffect(() => {
    if (!wanted) return;
    let current = true;
    audioSummary(data).then(
      (value) => current && setSummary(value),
      () => {},
    );
    return () => {
      current = false;
    };
  }, [data, wanted]);
  return summary;
}

function useModel(path, data, wanted) {
  const [image, setImage] = useState(null);
  useEffect(() => {
    if (!wanted) return;
    let current = true;
    const abort = new AbortController();
    modelThumbnail(path, data, abort.signal).then(
      (value) => current && setImage(value),
      () => {},
    );
    return () => {
      current = false;
      abort.abort();
    };
  }, [path, data, wanted]);
  return image;
}

const duration = (seconds) =>
  `${Math.floor(seconds / 60)}:${String(Math.floor(seconds % 60)).padStart(2, "0")}`;

export function Thumbnail({ path, data }) {
  const element = useRef(),
    seen = useSeen(element),
    [failed, setFailed] = useState(false),
    kind = fileKind(path),
    sound = useAudio(data, seen && kind === "audio"),
    model = useModel(path, data, seen && kind === "model");
  let content = <Icon name={fileIcon(path)} size={30} />;
  if (seen && kind === "image" && !failed)
    content = (
      <img src={imageURL(path, data)} alt="" onError={() => setFailed(true)} />
    );
  else if (seen && kind === "text") content = <pre>{excerpt(data)}</pre>;
  else if (model) content = <img src={model} alt="" />;
  else if (sound)
    content = (
      <>
        <svg viewBox="0 0 96 40" aria-hidden="true">
          {sound.peaks.map((peak, i) => (
            <path
              key={i}
              d={`M${i * 4 + 2} ${20 - peak * 18 - 1}v${peak * 36 + 2}`}
            />
          ))}
        </svg>
        <small>{duration(sound.duration)}</small>
      </>
    );
  return (
    <span className={`thumbnail kind-${kind}`} ref={element}>
      {content}
    </span>
  );
}

function TextBody({ data }) {
  const text = useMemo(() => decode(data).slice(0, 100_000), [data]);
  return <pre tabIndex={0}>{text}</pre>;
}

function PreviewBody({ path, data }) {
  const kind = fileKind(path);
  if (kind === "image") return <img src={imageURL(path, data)} alt={path} />;
  if (kind === "audio")
    return <audio controls src={audioURL(path, data)} aria-label={path} />;
  if (kind === "text" || kind === "scene") return <TextBody data={data} />;
  return <Thumbnail path={path} data={data} />;
}

/** A read-only view for files that have no editor. */
export function FilePreview() {
  const s = studio,
    dialog = useRef(),
    path = s.filePreview,
    entry = path && s.snapshot && file(s.snapshot, path);
  useEffect(() => {
    if (!entry) return;
    const previous = document.activeElement;
    dialog.current.focus();
    return () => previous?.focus?.();
  }, [path]);
  useEffect(() => {
    // Undo can remove the previewed file; do not reopen it on Redo.
    if (path && !entry) {
      s.filePreview = null;
      s.emit();
    }
  }, [path, entry]);
  if (!entry) return null;
  const close = () => {
    s.filePreview = null;
    s.emit();
  };
  return (
    <div
      className="file-preview-backdrop"
      onPointerDown={(event) => event.target === event.currentTarget && close()}
    >
      <section
        className="file-preview panel"
        role="dialog"
        aria-modal="true"
        aria-label={path}
        tabIndex={-1}
        ref={dialog}
        onKeyDown={(event) => {
          if (event.key === "Escape") {
            event.stopPropagation();
            close();
          }
        }}
      >
        <div className="panel-heading">
          <h2>
            <Icon name={fileIcon(path)} size={15} />
            {path}
          </h2>
          <span />
          <Button icon="close" label={t("Close preview")} onClick={close} />
        </div>
        <div className="file-preview-body">
          <PreviewBody path={path} data={entry.data} />
        </div>
        <div className="file-preview-status">
          <span>{fileSize(entry.data)}</span>
          {path === startupScenePath(s.snapshot) && (
            <span>{t("startup scene")}</span>
          )}
          {s.repository.current && (
            <Button
              icon="download"
              onClick={() =>
                download(
                  path.split("/").at(-1),
                  bytes(entry.data),
                  "application/octet-stream",
                )
              }
            >
              {t("Download asset")}
            </Button>
          )}
        </div>
      </section>
    </div>
  );
}
