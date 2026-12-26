import React, { useEffect, useId, useMemo, useRef, useState } from "react";
import { attachmentImageSource } from "../attachments.js";
import { Button, Icon } from "./controls.jsx";
import { t, currentLanguage } from "../localization.js";

export function AttachmentChips({ items, files, onRemove, disabled = false }) {
  const [preview, setPreview] = useState(null);
  const dialog = useRef();
  const opener = useRef();
  const title = useId();
  const sources = useMemo(
    () => items.map((item) => attachmentImageSource(item, files)),
    [files, items],
  );
  useEffect(() => {
    if (preview && !dialog.current?.open) dialog.current?.showModal();
  }, [preview]);
  if (!items.length) return null;
  return (
    <>
      <div className="composer-attachments" aria-label={t("Attached files")}>
        {items.map((item, index) => {
          const src = sources[index];
          const name = item.name || item.path?.split("/").at(-1);
          const contents = (
            <>
              {src ? (
                <img
                  src={files ? src : item.preview || src}
                  alt=""
                  loading="lazy"
                  decoding="async"
                />
              ) : (
                <span className="composer-attachment-icon">
                  <Icon
                    name={
                      { audio: "music", model: "cube", image: "image" }[
                        item.kind
                      ] || "file"
                    }
                    size={20}
                  />
                </span>
              )}
              <span className="composer-attachment-copy">
                <strong title={name}>{name}</strong>
                {item.size !== undefined && (
                  <small>
                    {t(
                      "{0} MB",
                      (item.size / 1024 / 1024).toLocaleString(
                        currentLanguage(),
                        {
                          maximumFractionDigits: 2,
                        },
                      ),
                    )}
                    {item.converted
                      ? ` · ${t("Converted for your project")}`
                      : ""}
                  </small>
                )}
              </span>
            </>
          );
          return (
            <div className="composer-attachment" key={item.id || item.path}>
              {src ? (
                <button
                  type="button"
                  className="attachment-preview-trigger"
                  aria-haspopup="dialog"
                  aria-label={t("Preview {0}", name)}
                  onClick={(event) => {
                    opener.current = event.currentTarget;
                    setPreview({ name, src });
                  }}
                >
                  {contents}
                </button>
              ) : (
                contents
              )}
              {onRemove && (
                <button
                  type="button"
                  aria-label={t("Remove attachment {0}", name)}
                  disabled={disabled}
                  onClick={() => onRemove(item.id || item.path)}
                >
                  <Icon name="close" size={12} />
                </button>
              )}
            </div>
          );
        })}
      </div>
      {sources.some(Boolean) && (
        <dialog
          ref={dialog}
          aria-labelledby={title}
          className="work-preview attachment-image-preview"
          onClose={() => {
            setPreview(null);
            opener.current?.focus();
          }}
        >
          {preview && (
            <>
              <header>
                <strong id={title}>{preview.name}</strong>
                <Button type="button" onClick={() => dialog.current.close()}>
                  {t("Close")}
                </Button>
              </header>
              {preview.failed ? (
                <p role="status">{t("Preview unavailable")}</p>
              ) : (
                <img
                  src={preview.src}
                  alt={preview.name}
                  onError={() =>
                    setPreview((current) =>
                      current === preview
                        ? { ...current, failed: true }
                        : current,
                    )
                  }
                />
              )}
            </>
          )}
        </dialog>
      )}
    </>
  );
}
