import React, { useEffect, useRef, useState } from "react";
import { t } from "../localization.js";
import { startLocalCodexLogin } from "../local-codex-login.js";

export function LocalCodexLogin({ available, connected, disabled, onConnect }) {
  const [state, setState] = useState({ status: "idle" });
  const [copyStatus, setCopyStatus] = useState("");
  const attempt = useRef(null);
  const panel = useRef(null);
  const focusInside = useRef(false);
  useEffect(() => {
    const leave = () => {
      void attempt.current?.cancel({ leaving: true });
      attempt.current = null;
      setState({ status: "idle" });
      setCopyStatus("");
    };
    addEventListener("pagehide", leave);
    return () => {
      removeEventListener("pagehide", leave);
      void attempt.current?.cancel();
      attempt.current = null;
    };
  }, []);

  const { status, userCode, verificationUrl } = state;
  useEffect(() => {
    if (
      focusInside.current &&
      !panel.current?.contains(document.activeElement)
    ) {
      const target =
        status === "connected"
          ? panel.current
          : panel.current?.querySelector("[data-codex-focus]");
      if (document.activeElement === document.body) target?.focus();
    }
  }, [status]);

  if (status === "connected")
    return (
      <p className="fine-print" role="status" tabIndex={-1} ref={panel}>
        {t("Codex connected. Choose a model to continue.")}
      </p>
    );
  if (connected) return null;
  if (!available)
    return (
      <p className="fine-print">
        {t("Local Codex is unavailable on this development server.")}
      </p>
    );

  const active = ["starting", "pending", "verifying", "cancelling"].includes(
    status,
  );
  const messages = {
    starting: t("Requesting a device code…"),
    pending: t("Waiting for confirmation on OpenAI…"),
    verifying: t("Loading Codex models…"),
    cancelling: t("Cancelling Codex sign-in…"),
    cancelled: t("Codex sign-in cancelled."),
    expired: t("The device code expired."),
    failed: t(
      "Could not sign in to Codex. Check that device code authorization is enabled in ChatGPT settings and try again.",
    ),
    busy: t("Another Codex sign-in or connection is already in use."),
    unavailable: t("Local Codex is unavailable on this development server."),
    unsupported: t(
      "Update Codex on this development server to use device code sign-in.",
    ),
    signedout: t("Sign in to Ada Cloud to connect Codex."),
  };

  const start = () => {
    if (attempt.current || active || disabled) return;
    focusInside.current = panel.current.contains(document.activeElement);
    setCopyStatus("");
    const login = startLocalCodexLogin({
      update: setState,
      connect: onConnect,
    });
    attempt.current = login;
    void login.done.finally(() => {
      if (attempt.current === login) attempt.current = null;
    });
  };
  const cancel = async () => {
    const login = attempt.current;
    focusInside.current = panel.current.contains(document.activeElement);
    setState({ status: "cancelling" });
    setCopyStatus("");
    await login?.cancel();
    if (attempt.current === login || attempt.current === null) {
      attempt.current = null;
      setState({ status: "cancelled" });
    }
  };

  return (
    <div
      className={active ? "codex-device-login pending" : "codex-device-login"}
      ref={panel}
    >
      {status === "pending" && (
        <>
          <p>{t("Open the OpenAI sign-in page and enter this code.")}</p>
          <div className="codex-device-actions">
            <samp aria-label={t("Device code")}>{userCode}</samp>
            <button
              type="button"
              className="button"
              onClick={async () => {
                const login = attempt.current;
                let result = "copied";
                try {
                  await navigator.clipboard.writeText(userCode);
                } catch {
                  result = "failed";
                }
                if (attempt.current === login) setCopyStatus(result);
              }}
            >
              {t("Copy device code")}
            </button>
          </div>
          <span className="fine-print" role="status">
            {copyStatus === "copied" && t("Code copied.")}
            {copyStatus === "failed" && t("Select and copy the code manually.")}
          </span>
        </>
      )}
      {messages[status] && (
        <p className="fine-print" role="status">
          {messages[status]}
        </p>
      )}
      <div className="codex-device-actions">
        {status === "pending" && (
          <a
            className="button primary"
            href={verificationUrl}
            target="_blank"
            rel="noopener noreferrer"
          >
            {t("Open OpenAI sign-in")}
          </a>
        )}
        {active ? (
          <button
            type="button"
            className="button"
            disabled={status === "cancelling"}
            data-codex-focus=""
            onClick={cancel}
          >
            {t("Cancel")}
          </button>
        ) : (
          <button
            type="button"
            className="button"
            disabled={disabled}
            data-codex-focus=""
            onClick={start}
          >
            {status === "expired"
              ? t("Get a new code")
              : t("Sign in to Codex by device code")}
          </button>
        )}
      </div>
    </div>
  );
}
