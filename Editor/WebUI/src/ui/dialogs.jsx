import { contractPolicy, changeContractPolicy } from "../adascript-drafts.js";
import { AssistantConnection } from "./assistant-connection.jsx";
import React from "react";
import { studio } from "./state.js";
import { useEffect, useRef, useState } from "react";
import { Icon, Mark, Button, act, entityIcon } from "./controls.jsx";
import { t, currentLanguage } from "../localization.js";
import { chatGPTUsageURL } from "../chatgpt-plan.js";

function Modal({ title, onClose, children }) {
  useEffect(() => {
    const listener = (e) => {
      if (e.key === "Escape") onClose();
    };
    window.addEventListener("keydown", listener);
    return () => window.removeEventListener("keydown", listener);
  }, []);
  return (
    <div
      className="modal-backdrop"
      onMouseDown={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
    >
      <section
        className="modal panel"
        role="dialog"
        aria-modal="true"
        aria-label={title}
      >
        <div className="panel-heading">
          <h2>{title}</h2>
          <Button icon="close" label={t("Close window")} onClick={onClose} />
        </div>
        {children}
      </section>
    </div>
  );
}
function LocalPlanSettings({ plan, disabled, picker }) {
  const [change, setChange] = useState(false);
  const panel = useRef(null);
  const connection = plan.connection;
  const connected = connection?.status === "connected";
  const waiting = plan.phase === "authorize";
  const welcome = connected && plan.firstConnection && !plan.error;
  const lastPhase = useRef(plan.phase);
  useEffect(() => {
    if (
      lastPhase.current &&
      !plan.busy &&
      document.activeElement === document.body
    )
      panel.current?.querySelector("select:enabled,button:enabled")?.focus();
    lastPhase.current = plan.phase;
  }, [plan.phase]);
  const acknowledge = () => {
    plan.dismissConfirmation();
    requestAnimationFrame(() =>
      panel.current?.querySelector("select:enabled")?.focus(),
    );
  };
  const signIn = (fresh, registration) => {
    setChange(false);
    void plan.connect(window, fresh, registration);
  };
  return (
    <div ref={panel} className="local-plan" aria-live="polite">
      {plan.error && (
        <p role="alert" className="fine-print">
          {plan.error.message}
        </p>
      )}
      {plan.busy ? (
        <>
          <p className="fine-print">
            {waiting
              ? t("Waiting for ChatGPT…")
              : plan.phase === "disconnect"
                ? t("Disconnecting ChatGPT…")
                : t("Checking ChatGPT connection…")}
          </p>
          {waiting && (
            <button className="button" onClick={() => plan.cancel()}>
              {t("Cancel")}
            </button>
          )}
        </>
      ) : welcome ? (
        <>
          <p className="fine-print">
            {t(
              "Your ChatGPT plan is connected. Manage usage in ChatGPT settings.",
            )}
          </p>
          <button className="button primary" onClick={acknowledge}>
            {t("Got it")}
          </button>
        </>
      ) : change || !connected ? (
        <>
          <p className="fine-print">
            {change
              ? t(
                  "Your current account stays connected until you finish signing in.",
                )
              : t(
                  "Use your ChatGPT plan for assistant requests. Ada AI credits stay untouched.",
                )}
          </p>
          {connection?.alternatives?.map(({ id, account }) => (
            <button
              key={id}
              className="button"
              disabled={disabled}
              onClick={() => signIn(false, id)}
            >
              {t("Continue with ChatGPT")} · {account}
            </button>
          ))}
          <button
            className="button plan-sign-in"
            disabled={disabled}
            onClick={() => signIn(change)}
          >
            {t("Continue with ChatGPT")}
          </button>
          {change ? (
            <button className="button" onClick={() => setChange(false)}>
              {t("Cancel")}
            </button>
          ) : (
            connection?.registered && (
              <button
                className="button"
                disabled={disabled}
                onClick={() => signIn(true)}
              >
                {t("Change ChatGPT account")}
              </button>
            )
          )}
        </>
      ) : (
        <>
          <p className="fine-print">
            <strong>{t("Connected")}</strong> · {connection.account}
          </p>
          {picker}
          <div className="chatgpt-plan-actions">
            {plan.error && (
              <button
                className="button"
                disabled={disabled}
                onClick={() => plan.refresh()}
              >
                {t("Try again")}
              </button>
            )}
            <a
              className="button"
              href={chatGPTUsageURL}
              target="_blank"
              rel="noopener noreferrer"
            >
              {t("Manage usage")}
            </a>
            <button
              className="button"
              disabled={disabled}
              onClick={() => setChange(true)}
            >
              {t("Change ChatGPT account")}
            </button>
            <button
              className="button"
              disabled={disabled}
              onClick={() => plan.disconnect()}
            >
              {t("Disconnect")}
            </button>
          </div>
        </>
      )}
    </div>
  );
}

function ChatGPTPlanSettings({ plan, disabled, picker }) {
  if (plan.local)
    return (
      <LocalPlanSettings plan={plan} disabled={disabled} picker={picker} />
    );
  const connection = plan.connection;
  const connected = connection?.status === "connected";
  const limited = connection?.status === "limited";
  const declined = connection?.status === "declined";
  let status = t("Use your ChatGPT plan for eligible agent requests.");
  if (connected) status = t("ChatGPT plan usage is enabled.");
  if (declined)
    status = t("Plan usage is disabled. Reconnect to grant permission.");
  if (limited) status = t("This app reached a ChatGPT usage limit.");
  if (plan.phase === "authorize") status = t("Waiting for ChatGPT…");
  return (
    <div className="chatgpt-plan-settings">
      {connection?.account && <p>{connection.account}</p>}
      <p className="fine-print" role="status">
        {plan.error?.message || status}
      </p>
      {connected && plan.firstConnection && (
        <div className="chatgpt-plan-actions" role="status">
          <p>
            {t(
              "Your ChatGPT plan is connected. Select a model to use it for eligible requests.",
            )}
          </p>
          <button className="button" onClick={() => plan.dismissConfirmation()}>
            {t("Got it")}
          </button>
        </div>
      )}
      <div className="chatgpt-plan-actions">
        {plan.phase === "authorize" && (
          <button className="button" onClick={() => plan.cancel()}>
            {t("Cancel")}
          </button>
        )}
        {!connected && !limited && !plan.busy && (
          <button
            className="button primary"
            disabled={disabled}
            onClick={() => plan.connect()}
          >
            {t("Continue with ChatGPT")}
          </button>
        )}
        {(connected || limited) && (
          <a
            className="button"
            href={chatGPTUsageURL}
            target="_blank"
            rel="noopener noreferrer"
          >
            {t("Manage usage")}
          </a>
        )}
        {(connected || limited) && !plan.busy && (
          <button
            className="button"
            disabled={disabled}
            onClick={() => plan.connect()}
          >
            {t("Change ChatGPT account")}
          </button>
        )}
        {(connected || limited || declined) && (
          <button
            className="button"
            disabled={disabled || plan.busy}
            onClick={() => plan.disconnect()}
          >
            {t("Disconnect")}
          </button>
        )}
      </div>
    </div>
  );
}

export function ProjectSettings() {
  const s = studio;
  const [error, setError] = useState("");
  const mode = contractPolicy(s.document.snapshot);
  function close() {
    s.projectSettings = false;
    s.emit();
    s.projectSettingsTrigger?.focus();
    s.projectSettingsTrigger = null;
  }
  return (
    <Modal title={t("Project settings")} onClose={close}>
      <div className="modal-body">
        <label className="field-label">
          {t("AdaScript contracts")}
          <select
            autoFocus
            aria-describedby="contract-help"
            disabled={s.document.readOnly || s.running}
            value={mode}
            onChange={(event) => {
              try {
                changeContractPolicy(s, event.target.value);
                setError("");
              } catch (failure) {
                setError(failure.message);
              }
            }}
          >
            <option value="auto">{t("Auto")}</option>
            <option value="project">{t("Whole project")}</option>
            <option value="off">{t("Off")}</option>
          </select>
        </label>
        <p id="contract-help" className="muted" aria-live="polite">
          {mode === "auto"
            ? t(
                "The agent adds @contracts to new gameplay rule files. The compiler checks only marked files.",
              )
            : mode === "project"
              ? t(
                  "The compiler checks contracts in all files. The agent adds conditions to new gameplay rules.",
                )
              : t(
                  "Contract checks are off. The agent leaves existing annotations in place and adds no new ones.",
                )}
        </p>
        {error && <p role="alert">{error}</p>}
      </div>
    </Modal>
  );
}

function Settings() {
  const trigger = useRef(globalThis.document?.activeElement);
  function close() {
    studio.settings = false;
    studio.emit();
    requestAnimationFrame(() => {
      const target = trigger.current;
      if (target?.isConnected && target !== document.body) target.focus();
      else document.querySelector(".model-picker")?.focus();
    });
  }
  return (
    <Modal title={t("Your assistant")} onClose={close}>
      <AssistantConnection
        key={studio.status === "signedout" ? undefined : studio.account?.id}
        studio={studio}
        PlanSettings={ChatGPTPlanSettings}
        close={close}
      />
    </Modal>
  );
}
function History() {
  const s = studio;
  return (
    <Modal
      title={t("Your world’s history")}
      onClose={() => {
        s.history = false;
        s.emit();
      }}
    >
      <div className="modal-body">
        <p className="muted">
          {t("Return to any checkpoint. Restoring creates a new version.")}
        </p>
        <button
          className="button primary wide"
          onClick={act(() => s.checkpoint())}
        >
          <Icon name="plus" size={16} />
          {t("Save checkpoint")}
        </button>
        <div className="history-list">
          {s.checkpoints.map((c) => (
            <button key={c.revision} onClick={act(() => s.restore(c.revision))}>
              <Icon name="history" />
              <span>
                <strong>{t("Version {0}", c.revision)}</strong>
                <small>
                  {new Date(c.updatedAt * 1000).toLocaleString(
                    currentLanguage(),
                  )}
                </small>
              </span>
              <Icon name="undo" size={15} />
            </button>
          ))}
        </div>
      </div>
    </Modal>
  );
}

function LeaveProject() {
  const s = studio;
  const stay = () => {
    if (s.leaving) return;
    s.leavePrompt = "";
    s.emit();
  };
  return (
    <Modal title={t("Could not save the project to Cloud")} onClose={stay}>
      <div className="modal-body">
        <p>
          {t(
            "Your project “{0}” stays open. Retry saving or save a local copy before returning to Playground.",
            s.snapshot.title,
          )}
        </p>
        <p className="muted">
          {t(
            "The local copy is available only on this device. Studio will restore it the next time you open the project. Download a ZIP for a separate backup.",
          )}
        </p>
        <p role="status">{s.leavePrompt}</p>
        <div className="leave-actions">
          <Button autoFocus disabled={s.leaving} onClick={stay}>
            {t("Stay in project")}
          </Button>
          <Button
            disabled={s.leaving}
            onClick={act(() => s.export())}
            icon="download"
          >
            {t("Download ZIP")}
          </Button>
          <Button disabled={s.leaving} onClick={act(() => s.browseProjects())}>
            {t("Retry saving")}
          </Button>
          <Button
            disabled={s.leaving}
            className="primary"
            onClick={act(() => s.browseProjects(true))}
          >
            {t("Save locally and leave")}
          </Button>
        </div>
      </div>
    </Modal>
  );
}

export { Settings, History, LeaveProject, Modal };
