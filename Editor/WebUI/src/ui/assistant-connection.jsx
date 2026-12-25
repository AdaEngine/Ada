import React, { useEffect, useRef, useState } from "react";
import { discoverModels, endpointBase } from "../assistant-endpoint.js";
import { languagePreference, setLanguage, t } from "../localization.js";
import { providersForMode } from "../provider-settings.js";
import { AICredits } from "./ai-credits.jsx";
import { Icon } from "./controls.jsx";
import { LocalCodexLogin } from "./local-codex-login.jsx";

function FieldSelect({ label, children, onChange, ...props }) {
  return (
    <label className="field-label">
      {label}
      <span className="assistant-select">
        <select
          aria-label={label}
          {...props}
          onChange={(event) => onChange(event.target.value)}
        >
          {children}
        </select>
        <Icon name="down" size={14} />
      </span>
    </label>
  );
}

function EndpointFields({ tested, format, disabled, onTest }) {
  const [url, setURL] = useState(tested?.base || "");
  const [key, setKey] = useState(tested?.key || "");
  const [error, setError] = useState(null);
  const [busy, setBusy] = useState(false);
  const attempt = useRef(null);
  const base = endpointBase(url);
  useEffect(() => () => attempt.current?.abort(), []);

  function invalidate() {
    attempt.current?.abort();
    attempt.current = null;
    setError(null);
    setBusy(false);
    onTest(null);
  }

  async function test() {
    invalidate();
    if (busy || disabled || !base || !key.trim()) return;
    const controller = new AbortController();
    attempt.current = controller;
    setBusy(true);
    try {
      const connection = { format, base, key: key.trim() };
      const models = await discoverModels(connection, controller.signal);
      if (controller.signal.aborted) return;
      const verified = {
        ...connection,
        models,
        id: "endpoint:" + crypto.randomUUID(),
      };
      onTest(verified);
    } catch (failure) {
      if (!controller.signal.aborted) setError(failure);
    } finally {
      if (attempt.current === controller) {
        setBusy(false);
        attempt.current = null;
      }
    }
  }

  const invalid = url.trim() !== "" && !base;
  return (
    <>
      <label className="field-label">
        {t("API endpoint")}
        <input
          type="url"
          disabled={disabled}
          autoComplete="off"
          spellCheck={false}
          placeholder="https://api.example.org/v1"
          value={url}
          aria-invalid={invalid}
          aria-describedby="endpoint-help"
          onChange={(event) => {
            invalidate();
            setURL(event.target.value);
            setKey("");
          }}
        />
      </label>
      <label className="field-label">
        {t("API key")}
        <input
          type="password"
          disabled={disabled}
          autoComplete="off"
          spellCheck={false}
          value={key}
          placeholder={t("Selected provider API key")}
          onChange={(event) => {
            invalidate();
            setKey(event.target.value);
          }}
        />
      </label>
      <p className="fine-print" id="endpoint-help">
        {invalid
          ? t("Use an HTTPS base URL ending in a version such as /v1.")
          : t(
              "The key stays in this tab and is sent only to the endpoint above.",
            )}
      </p>
      <div className="endpoint-test">
        <p className="fine-print" role={error ? "alert" : "status"}>
          {error?.message ||
            (busy ? (
              t("Connecting…")
            ) : tested ? (
              <>
                <Icon name="check" size={14} />
                {t("Connected")}
              </>
            ) : null)}
        </p>
        <button
          className="button"
          disabled={!busy && (disabled || !base || !key.trim())}
          onClick={test}
        >
          {busy
            ? t("Cancel")
            : tested
              ? t("Test again")
              : error
                ? t("Try again")
                : t("Test connection")}
        </button>
      </div>
    </>
  );
}

export function AssistantConnection({ studio: s, PlanSettings, close }) {
  const accountID = s.status === "signedout" ? null : s.account?.id;
  const disabled = s.running || s.admitting || s.status === "loading";
  const codexProviders = providersForMode(s, "codex");
  const codexAvailable = !!(
    codexProviders.length ||
    (s.development?.codexDeviceLogin && accountID)
  );
  const active =
    s.billingMode === "byok" && accountID && s.endpoint?.accountID === accountID
      ? s.endpoint
      : null;
  const [mode, setMode] = useState(
    s.billingMode === "codex" ? "byok" : s.billingMode,
  );
  const [format, setFormat] = useState(
    s.billingMode === "codex" && codexAvailable
      ? "codex"
      : active?.format || "openai",
  );
  const [endpoint, setEndpoint] = useState(active);
  const [providerID, setProviderID] = useState(s.providerID);
  const [modelID, setModelID] = useState(
    active || s.billingMode !== "byok" ? s.modelID : "",
  );
  const own = mode === "byok";
  const codex = own && format === "codex";
  const plan = mode === "chatgpt-plan";
  const localPlan = plan && s.chatGPTPlan.local;
  const connection = localPlan && s.chatGPTPlan.connection;
  const welcome = localPlan && s.chatGPTPlan.firstConnection;
  const providers = providersForMode(s, codex ? "codex" : mode);
  const provider =
    own && !codex
      ? endpoint
      : providers.find((p) => p.id === providerID) || providers[0];
  const models = provider?.models || [];
  const selected =
    models.find((m) => m.id === modelID && m.tools) ||
    (!own && !localPlan && models.find((m) => m.tools));
  const showModels = own
    ? models.length > 0
    : !plan || s.chatGPTPlan.connection?.status === "connected";
  const canApply =
    !disabled &&
    selected &&
    showModels &&
    (!plan || !s.chatGPTPlan.busy) &&
    (!own || accountID);

  useEffect(() => {
    if (plan) void s.chatGPTPlan.refresh();
    if (localPlan) {
      const cancel = () => s.chatGPTPlan.cancel();
      window.addEventListener("pagehide", cancel);
      return () => {
        window.removeEventListener("pagehide", cancel);
        cancel();
      };
    }
  }, [plan, accountID]);
  useEffect(() => {
    if (localPlan)
      setModelID(s.billingMode === "chatgpt-plan" ? s.modelID : "");
  }, [localPlan, connection?.connectionID]);
  const picker = showModels && (
    <FieldSelect
      label={t("Model")}
      disabled={disabled || !models.length || (localPlan && s.chatGPTPlan.busy)}
      value={selected?.id || ""}
      onChange={setModelID}
    >
      {(!models.length || own || localPlan) && (
        <option value="" disabled>
          {models.length ? t("Choose a model") : t("No models available")}
        </option>
      )}
      {models.map((m) => (
        <option key={m.id} value={m.id} disabled={!m.tools}>
          {m.tools ? m.title : t("{0} — no tools", m.title)}
        </option>
      ))}
    </FieldSelect>
  );
  function changeConnection(value) {
    setEndpoint(value);
    setModelID("");
  }
  function apply() {
    if (!canApply || accountID !== s.account?.id) return;
    s.endpoint = own && !codex ? { ...endpoint, accountID } : null;
    s.apiKey = "";
    s.billingMode = codex ? "codex" : mode;
    s.providerID = provider.id;
    s.modelID = selected.id;
    close();
  }
  return (
    <div className="modal-body assistant-connection">
      <FieldSelect
        label={t("Interface language")}
        value={languagePreference()}
        onChange={(value) => {
          setLanguage(value);
          s.emit();
        }}
      >
        <option value="system">{t("System language")}</option>
        <option value="en">English</option>
        <option value="ru">Русский</option>
      </FieldSelect>
      {!accountID && s.status !== "loading" && (
        <p className="fine-print" role="status">
          {t("Sign in to Ada Cloud to create and save projects.")}
        </p>
      )}
      <div className="segmented">
        {[
          ["ada", "Ada AI"],
          ["byok", t("Your API key")],
          ...(s.chatGPTPlan.enabled
            ? [["chatgpt-plan", t("ChatGPT plan")]]
            : []),
        ].map(([id, title]) => (
          <button
            key={id}
            disabled={disabled}
            className={mode === id ? "active" : ""}
            aria-pressed={mode === id}
            onClick={() => {
              if (mode !== id) {
                changeConnection(null);
                setMode(id);
                setProviderID("");
              }
            }}
          >
            {title}
          </button>
        ))}
      </div>
      {mode === "ada" && <AICredits details />}
      {plan && (
        <PlanSettings
          plan={s.chatGPTPlan}
          disabled={disabled}
          picker={picker}
        />
      )}
      {own ? (
        <FieldSelect
          label={t("Provider")}
          disabled={disabled}
          value={format}
          onChange={(value) => {
            changeConnection(null);
            setFormat(value);
          }}
        >
          <option value="openai">{t("OpenAI compatible")}</option>
          <option value="anthropic">{t("Anthropic compatible")}</option>
          {codexAvailable && <option value="codex">Codex</option>}
        </FieldSelect>
      ) : (
        showModels &&
        !localPlan && (
          <FieldSelect
            label={t("Provider")}
            disabled={disabled || !providers.length}
            value={provider?.id || ""}
            onChange={(value) => {
              setProviderID(value);
              setModelID("");
            }}
          >
            {!providers.length && (
              <option value="">
                {s.status === "loading"
                  ? t("Loading providers…")
                  : t("No providers available")}
              </option>
            )}
            {providers.map((p) => (
              <option key={p.id} value={p.id}>
                {p.title}
              </option>
            ))}
          </FieldSelect>
        )
      )}
      {own && !codex && (
        <EndpointFields
          key={format}
          format={format}
          tested={endpoint}
          disabled={disabled || !accountID}
          onTest={changeConnection}
        />
      )}
      {codex && (
        <>
          <p className="fine-print">
            {t(
              "Uses the Codex CLI sign-in on this computer. No API key is needed.",
            )}
          </p>
          <LocalCodexLogin
            available={s.development?.codexDeviceLogin}
            connected={!!codexProviders.length}
            disabled={disabled || !accountID}
            onConnect={(values) => {
              if (!s.settings || s.account?.id !== accountID) return;
              s.providers = values;
              setModelID("");
              s.emit();
            }}
          />
        </>
      )}
      {!localPlan && picker}
      {(!localPlan ||
        (showModels &&
          !welcome &&
          !s.chatGPTPlan.busy &&
          models.length > 0)) && (
        <button
          className="button primary wide"
          disabled={!canApply}
          onClick={apply}
        >
          {t("Continue")}
        </button>
      )}
    </div>
  );
}
