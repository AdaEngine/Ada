import React, { useEffect, useRef, useState } from "react";
import { studio } from "./state.js";
import { t, currentLanguage } from "../localization.js";
import "../cloud-panel.css";
let panels;
// The files keep stable names; the content hash keeps a CDN from pairing old panels with a new shell.
const versions =
  typeof __CLOUD_PANELS_VERSIONS__ === "object"
    ? __CLOUD_PANELS_VERSIONS__
    : {};
function asset(name) {
  const version = versions[name];
  return new URL(version ? `${name}?v=${version}` : name, document.baseURI)
    .href;
}
function loadPanels() {
  if (!panels) {
    const style = document.createElement("link");
    style.rel = "stylesheet";
    style.href = asset("cloud-panels.css");
    document.head.append(style);
    panels = import(asset("cloud-panels.js")).catch((error) => {
      style.remove();
      panels = undefined;
      throw error;
    });
  }
  return panels;
}
export function CloudPanel({ route }) {
  const host = useRef();
  const language = currentLanguage();
  const [error, setError] = useState(false),
    [retry, setRetry] = useState(0);
  useEffect(() => {
    let live = true,
      unmount;
    setError(false);
    loadPanels()
      .then((module) => {
        if (!live) return;
        unmount = module.mountCloudPanel(host.current, {
          translate: t,
          getLanguage: currentLanguage,
          onNavigate: (path, options) => studio.router.navigate(path, options),
          onAuthenticated: async (account) => {
            if (!live) return;
            if (studio.account?.id !== account?.id) {
              studio.preview.stop();
              studio.document = null;
              studio.workspace = null;
              studio.projects = [];
              studio.resetAssistantForAccount();
              if (account) {
                await studio.start();
                return;
              }
            }
            studio.account = account;
            if (!account) studio.status = "signedout";
            studio.emit();
          },
        });
      })
      .catch(() => {
        if (live) setError(true);
      });
    return () => {
      live = false;
      unmount?.();
    };
  }, [route.href, retry]);
  useEffect(() => {
    let active = true;
    if (panels)
      panels
        .then((module) => {
          if (active) module.updateCloudPanelLanguage?.();
        })
        .catch(() => {});
    return () => {
      active = false;
    };
  }, [language]);
  return (
    <main className="playground-cloud-panel">
      {error && (
        <div role="alert">
          <p>
            {t(
              "We could not load your workspace. Check your connection and try again.",
            )}
          </p>
          <button onClick={() => setRetry((n) => n + 1)}>
            {t("Try again")}
          </button>
        </div>
      )}
      <div ref={host} />
    </main>
  );
}
