import { contractPolicy, changeContractPolicy } from "../adascript-drafts.js";
import { AICredits } from "./ai-credits.jsx";
import React from "react";
import { studio } from "./state.js";
import { useEffect, useState } from "react";
import { Icon, Mark, Button, act, entityIcon } from "./controls.jsx";
import {
  t,
  languagePreference,
  setLanguage,
  currentLanguage,
} from "../localization.js";
import { providersForMode, setBillingMode } from "../provider-settings.js";
import { chatGPTUsageURL } from "../chatgpt-plan.js";
import { LocalCodexLogin } from "./local-codex-login.jsx";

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
function ChatGPTPlanSettings({ plan, disabled }) {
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
  const s = studio;
  const [previewPlan, setPreviewPlan] = useState(false);
  const showingPlan = previewPlan || s.billingMode === "chatgpt-plan";
  const hasCodex = s.providers.some((p) => p.transport === "codex");
  const accountID = s.account?.id;
  const selectMode = (mode) => {
    setPreviewPlan(false);
    setBillingMode(s, mode);
  };
  useEffect(() => {
    if (showingPlan) void s.chatGPTPlan.refresh();
  }, [showingPlan, s.account?.id]);
  return (
    <Modal
      title={t("Your assistant")}
      onClose={() => {
        s.settings = false;
        s.emit();
      }}
    >
      <div className="modal-body">
        <label className="field-label">
          {t("Interface language")}
          <select
            aria-label={t("Interface language")}
            value={languagePreference()}
            onChange={(e) => {
              setLanguage(e.target.value);
              s.emit();
            }}
          >
            <option value="system">{t("System language")}</option>
            <option value="en">English</option>
            <option value="ru">Русский</option>
          </select>
        </label>
        <p className="muted">
          {t("Choose who will help you create your game.")}
        </p>
        {!s.account && s.status !== "loading" && (
          <p className="fine-print" role="status">
            {t("Sign in to Ada Cloud to create and save projects.")}
          </p>
        )}
        {s.development && accountID && (
          <LocalCodexLogin
            key={accountID}
            available={s.development.codexDeviceLogin}
            connected={hasCodex}
            disabled={s.running || s.admitting || s.status === "loading"}
            onConnect={(providers) => {
              if (!s.settings || s.account?.id !== accountID) return;
              s.providers = providers;
              selectMode("codex");
            }}
          />
        )}
        <div className="segmented">
          <button
            disabled={s.running || s.admitting}
            className={!showingPlan && s.billingMode === "ada" ? "active" : ""}
            onClick={() => {
              selectMode("ada");
            }}
          >
            Ada AI
          </button>
          <button
            disabled={s.running || s.admitting}
            className={!showingPlan && s.billingMode === "byok" ? "active" : ""}
            onClick={() => {
              selectMode("byok");
            }}
          >
            {t("Your API key")}
          </button>
          {hasCodex && (
            <button
              disabled={s.running || s.admitting}
              aria-pressed={!showingPlan && s.billingMode === "codex"}
              className={
                !showingPlan && s.billingMode === "codex" ? "active" : ""
              }
              onClick={() => selectMode("codex")}
            >
              {t("Local Codex")}
            </button>
          )}
          {s.chatGPTPlan.enabled && (
            <button
              disabled={s.running || s.admitting}
              aria-pressed={showingPlan}
              className={showingPlan ? "active" : ""}
              onClick={() => setPreviewPlan(s.billingMode !== "chatgpt-plan")}
            >
              {t("ChatGPT plan")}
            </button>
          )}
        </div>
        {!showingPlan && s.billingMode === "ada" && <AICredits details />}
        {!showingPlan && s.billingMode === "codex" && (
          <p className="fine-print">
            {t(
              "Uses the Codex CLI sign-in on this computer. No API key is needed.",
            )}
          </p>
        )}
        {showingPlan && (
          <ChatGPTPlanSettings
            plan={s.chatGPTPlan}
            disabled={s.running || s.admitting}
          />
        )}
        {!previewPlan && (
          <>
            <label className="field-label">
              {t("Provider")}
              <select
                disabled={
                  s.running || s.admitting || !providersForMode(s).length
                }
                value={s.providerID}
                onChange={(e) => {
                  s.providerID = e.target.value;
                  s.modelID = s.models.find((m) => m.tools)?.id || "";
                  s.emit();
                }}
              >
                {!providersForMode(s).length && (
                  <option value="">
                    {s.status === "loading"
                      ? t("Loading providers…")
                      : t("No providers available")}
                  </option>
                )}
                {providersForMode(s).map((p) => (
                  <option key={p.id} value={p.id}>
                    {p.title}
                  </option>
                ))}
              </select>
            </label>
            <label className="field-label">
              {t("Model")}
              <select
                disabled={s.running || s.admitting || !s.models.length}
                value={s.modelID}
                onChange={(e) => {
                  s.modelID = e.target.value;
                  s.emit();
                }}
              >
                {!s.models.length && (
                  <option value="">{t("No models available")}</option>
                )}
                {s.models.map((m) => (
                  <option key={m.id} value={m.id} disabled={!m.tools}>
                    {m.tools ? m.title : t("{0} — no tools", m.title)}
                  </option>
                ))}
              </select>
            </label>
            {s.billingMode === "byok" && (
              <>
                <label className="field-label">
                  {t("API key")}
                  <input
                    type="password"
                    disabled={s.running || s.admitting}
                    autoComplete="off"
                    value={s.apiKey}
                    onChange={(e) => {
                      s.apiKey = e.target.value;
                      s.emit();
                    }}
                    placeholder={t("Selected provider API key")}
                  />
                </label>
                <p className="fine-print">
                  {t(
                    "The key stays in this tab’s memory and is not included in the project.",
                  )}
                </p>
              </>
            )}
          </>
        )}
        <button
          className="button primary wide"
          disabled={
            previewPlan &&
            (s.running ||
              s.admitting ||
              s.chatGPTPlan.busy ||
              s.chatGPTPlan.connection?.status !== "connected" ||
              !providersForMode(s, "chatgpt-plan").some((provider) =>
                provider.models.some((model) => model.tools),
              ))
          }
          onClick={() => {
            if (previewPlan) selectMode("chatgpt-plan");
            s.settings = false;
            s.emit();
          }}
        >
          {t("Continue")}
        </button>
      </div>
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
