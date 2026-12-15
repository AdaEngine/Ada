// Collaboration session controls: sharing, joining, participants and following.
import React, { useEffect, useState } from "react";
import { studio } from "./state.js";
import { Button, act } from "./controls.jsx";
import { Modal } from "./dialogs.jsx";
import { normalizeCode } from "../collab/protocol.js";
import { t } from "../localization.js";
import "../session.css";

const formatCode = (code) => `${code.slice(0, 4)}-${code.slice(4)}`;
const collab = () => studio.collab;

function togglePanel(open = !collab().panel) {
  collab().panel = open;
  studio.emit();
}

function Avatar({ name, color }) {
  return (
    <span className="session-avatar" style={{ background: color }} title={name}>
      {Array.from(name)[0]?.toUpperCase()}
    </span>
  );
}

/** Header button. A guest also gets the way out. */
function SessionButton() {
  const session = collab();
  const count = session.role ? session.others.length + 1 : 0;
  return (
    <>
      {session.role && (
        <span className="session-avatars" aria-hidden="true">
          {session.others.slice(0, 4).map((p) => (
            <Avatar key={p.id} name={p.name} color={p.color} />
          ))}
        </span>
      )}
      <Button
        icon="users"
        active={session.panel}
        aria-expanded={session.panel}
        onClick={() => togglePanel()}
      >
        {count ? t("Session · {0}", count) : t("Session")}
        {session.waiting > 0 && (
          <span className="session-badge">{session.waiting}</span>
        )}
      </Button>
      {session.role === "guest" && (
        <Button icon="close" onClick={() => session.stop()}>
          {t("Leave session")}
        </Button>
      )}
    </>
  );
}

function JoinButton() {
  const session = collab();
  if (session.role) return <SessionButton />;
  return (
    <Button
      icon="users"
      onClick={() => {
        session.notice = null;
        session.joinOpen = true;
        studio.emit();
      }}
    >
      {t("Join session")}
    </Button>
  );
}

function Participant({ person }) {
  const session = collab();
  const presence = person.presence;
  const scene = session.scene();
  const elsewhere = presence && presence.scene !== scene;
  return (
    <li className="session-person">
      <Avatar name={person.name} color={person.color} />
      <span className="session-person-name">
        <b>{person.host ? `${person.name} · ${t("Host")}` : person.name}</b>
        <small className="muted">
          {!presence
            ? t("Connecting…")
            : presence.playing
              ? t("In game")
              : elsewhere
                ? t("In another scene: {0}", presence.scene.split("/").at(-1))
                : presence.scene.split("/").at(-1)}
        </small>
      </span>
      <Button
        className="small"
        disabled={!presence || elsewhere}
        active={session.following === person.id}
        onClick={act(async () => {
          if (session.following === person.id) return session.stopFollowing();
          if (studio.playing || studio.view !== "editor") await studio.stop();
          session.follow(person.id);
        })}
      >
        {session.following === person.id ? t("Stop following") : t("Follow")}
      </Button>
      {session.role === "host" && (
        <Button
          icon="close"
          label={t("Remove {0} from the session", person.name)}
          onClick={() => session.remove(person.id)}
        />
      )}
    </li>
  );
}

function SessionPanel() {
  const session = collab();
  const [copied, setCopied] = useState(false);
  useEffect(() => {
    const listener = (event) => {
      if (event.key === "Escape") togglePanel(false);
    };
    window.addEventListener("keydown", listener);
    return () => window.removeEventListener("keydown", listener);
  }, []);
  const minutes = Math.max(
    0,
    Math.round((session.expiresAt - Date.now() / 1000) / 60),
  );
  return (
    <aside
      className="session-panel panel"
      role="dialog"
      aria-label={t("Collaboration session")}
    >
      <div className="panel-heading">
        <h2>
          {t("Collaboration session")}
          {session.role === "host" && (
            <small className="muted">{t("{0} min left", minutes)}</small>
          )}
        </h2>
        <Button
          icon="close"
          label={t("Close window")}
          onClick={() => togglePanel(false)}
        />
      </div>
      <div className="session-body">
        {!session.role && (
          <>
            <p className="muted">
              {t(
                "Others see your project and camera. They cannot change anything.",
              )}
            </p>
            <Button
              className="primary"
              icon="users"
              disabled={session.connecting || !studio.document}
              onClick={act(() => session.host())}
            >
              {session.connecting ? t("Connecting…") : t("Share session")}
            </Button>
          </>
        )}
        {session.role === "host" && (
          <>
            <div className="session-code">
              <output aria-label={t("Code")}>{formatCode(session.code)}</output>
              <Button
                className="small"
                onClick={act(async () => {
                  await navigator.clipboard.writeText(formatCode(session.code));
                  setCopied(true);
                })}
              >
                {copied ? t("Copied") : t("Copy code")}
              </Button>
            </div>
            <p className="muted">
              {t(
                "The project is not uploaded to the cloud. Only people you let in receive its files.",
              )}
            </p>
            {session.session.pending.map((guest) => (
              <div className="session-request" role="alert" key={guest.id}>
                <b>{t("{0} wants to join", guest.name)}</b>
                <small className="muted">
                  {t(
                    "The guest chose this name. Letting them in shares the project and allows supported clients to edit.",
                  )}
                </small>
                <div>
                  <Button
                    className="primary small"
                    onClick={() => session.admit(guest.id)}
                  >
                    {t("Let in")}
                  </Button>
                  <Button
                    className="small"
                    onClick={() => session.decline(guest.id)}
                  >
                    {t("Decline")}
                  </Button>
                </div>
              </div>
            ))}
          </>
        )}
        {session.role && (
          <ul className="session-people">
            <li className="session-person">
              <Avatar
                name={studio.account?.name || "Ada"}
                color={session.ownColor}
              />
              <span className="session-person-name">
                <b>{session.role === "host" ? t("You · host") : t("You")}</b>
              </span>
            </li>
            {session.others.map((person) => (
              <Participant key={person.id} person={person} />
            ))}
          </ul>
        )}
        {session.role === "host" &&
          !session.others.length &&
          !session.waiting && (
            <p className="muted">{t("Waiting for a guest…")}</p>
          )}
        {session.role && (
          <Button className="session-leave" onClick={() => session.stop()}>
            {session.role === "host" ? t("End session") : t("Leave session")}
          </Button>
        )}
      </div>
    </aside>
  );
}

const megabytes = (bytes) => (bytes / 1024 / 1024).toFixed(1);

function JoinDialog() {
  const session = collab();
  const [code, setCode] = useState("");
  const [name, setName] = useState(studio.account?.name ?? "");
  const guest = session.role === "guest" ? session.session : null;
  // The dialog keeps its first handler for Escape: read the state when called.
  const close = () => collab().cancelJoin();
  const progress = guest?.progress;
  return (
    <Modal title={t("Join a session")} onClose={close}>
      <div className="modal-body">
        {!guest ? (
          <form
            className="session-join"
            onSubmit={(event) => {
              event.preventDefault();
              studio.action(() => session.join(code, name));
            }}
          >
            <label className="field-label">
              {t("Code")}
              <input
                autoFocus
                className="session-code-input"
                autoComplete="off"
                spellCheck={false}
                maxLength={11}
                value={code}
                onChange={(event) => setCode(event.target.value.toUpperCase())}
              />
            </label>
            <label className="field-label">
              {t("Your name")}
              <input
                maxLength={64}
                value={name}
                onChange={(event) => setName(event.target.value)}
              />
            </label>
            {!studio.account && (
              <p className="muted">
                {t("Sign in to join a session")}{" "}
                <a href="/account">{t("Sign in")}</a>
              </p>
            )}
            <Button
              className="primary"
              type="submit"
              disabled={
                session.connecting ||
                !studio.account ||
                !normalizeCode(code) ||
                !name.trim()
              }
            >
              {session.connecting ? t("Connecting…") : t("Join the session")}
            </Button>
          </form>
        ) : (
          <div className="session-join" role="status">
            {guest.state === "receiving" ? (
              <>
                <b>{t("Receiving the project")}</b>
                <progress
                  max={progress?.total || 1}
                  value={progress?.received || 0}
                />
                <small className="muted">
                  {t(
                    "{0} of {1} MB · the copy is deleted when you leave",
                    megabytes(progress?.received || 0),
                    megabytes(progress?.total || 0),
                  )}
                </small>
              </>
            ) : (
              <>
                <b>
                  {guest.state === "waiting"
                    ? t("Waiting for the host to let you in…")
                    : t("Connecting…")}
                </b>
                <small className="muted">{t("No files are sent yet.")}</small>
              </>
            )}
            <Button onClick={close}>{t("Cancel")}</Button>
          </div>
        )}
      </div>
    </Modal>
  );
}

const notices = () => ({
  ended: t("The session ended."),
  declined: t("The host declined your request."),
  removed: t("The host removed you from the session."),
  expired: t("The session reached its two-hour limit."),
  unreachable: t(
    "Could not connect. The session may be full or the host is offline.",
  ),
  failed: t("The session failed. Ask the host for a new code."),
});

/** Panels that float above the whole application. */
function SessionLayer() {
  const session = collab();
  const notice = session.notice && notices()[session.notice];
  const drafts = session.interruptedText || [];
  return (
    <>
      {session.panel && <SessionPanel />}
      {session.joinOpen && session.role !== "host" && !session.notice && (
        <JoinDialog />
      )}
      {(notice || drafts.length > 0) && (
        <div className="toast" role="status">
          <span>{notice || t("Your pending edit needs review.")}</span>
          {drafts.length > 0 && (
            <Button
              onClick={() =>
                studio.action(() => {
                  const text =
                    drafts.length === 1
                      ? drafts[0].text
                      : drafts
                          .map(({ path, text }) => path + "\n" + text)
                          .join("\n\n");
                  return navigator.clipboard.writeText(text);
                })
              }
            >
              {t("Copy pending text")}
            </Button>
          )}
          <Button
            icon="close"
            label={
              drafts.length ? t("Dismiss pending edit") : t("Dismiss message")
            }
            onClick={() => {
              session.joinOpen = false;
              session.interruptedText = [];
              session.dismissNotice();
            }}
          />
        </div>
      )}
    </>
  );
}

function FollowBanner() {
  const session = collab();
  const person = session.others.find((p) => p.id === session.following);
  if (!person || studio.view !== "editor") return null;
  return (
    <div
      className="session-follow"
      style={{ "--peer": person.color }}
      role="status"
    >
      <span className="session-follow-label">
        <i />
        {t("You are following {0}", person.name)}
        <Button className="small" onClick={() => session.stopFollowing()}>
          {t("Stop following")}
        </Button>
      </span>
    </div>
  );
}

export { FollowBanner, JoinButton, SessionButton, SessionLayer };
