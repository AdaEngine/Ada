import React, { useEffect, useRef, useState } from "react";
import {
  adjacentActivity,
  playtestCurrent,
  proposalCurrent,
  runProposal,
  updatePlaytest,
  updateProposal,
} from "../agent-work.js";
import { metadata } from "../documents.js";
import { t } from "../localization.js";
import {
  storeChoice,
  storeDraft,
  storeGroups,
  storeReplyFor,
} from "../store-replies.js";
import { testingCapabilities } from "../play-scenario.js";
import { act, Button, Icon } from "./controls.jsx";
import { Link, StoreMedia } from "./rich-reply.jsx";
import "./agent-work.css";

function duration(milliseconds) {
  const seconds = Math.max(0, Math.floor(milliseconds / 1000));
  return Math.floor(seconds / 60) + ":" + String(seconds % 60).padStart(2, "0");
}

const stateLabel = (state) =>
  ({
    running: t("In progress"),
    waiting: t("Waiting for your input"),
    done: t("Completed"),
    failed: t("Failed"),
    error: t("Failed"),
    cancelled: t("Stopped"),
    stopped: t("Stopped"),
    blocked: t("Blocked"),
  })[state] || t("Pending");

export const roleLabel = (role) => (role === "code" ? t("Code") : t("Scene"));

export function ActivityLog({ run, entries, toolLabel }) {
  const groups = adjacentActivity(entries);
  return (
    <details className="work-log">
      <summary>
        <strong>{t("Activity")}</strong>
        <span>
          {t("{0} actions", entries.length)}
          {run.status && " · " + stateLabel(run.status)}
          {Number.isFinite(run.elapsed) && " · " + duration(run.elapsed)}
        </span>
      </summary>
      {(run.waitMs > 0 || run.replyWaitMs > 0) && (
        <small>
          {t(
            "Waiting time: {0}",
            duration((run.waitMs || 0) + (run.replyWaitMs || 0)),
          )}
        </small>
      )}
      <ol>
        {groups.map((entry) => (
          <li key={entry.id}>
            <Icon
              name={
                entry.status === "done"
                  ? "check"
                  : entry.status === "running"
                    ? "rotate"
                    : "minus"
              }
              size={14}
            />
            <div>
              <span>
                {entry.worker ? roleLabel(entry.worker) : toolLabel(entry.name)}
              </span>
              {entry.step && <small>{entry.step}</small>}
              {entry.changes?.length > 0 && (
                <small>{entry.changes.join(", ")}</small>
              )}
            </div>
            <small>
              {entry.count > 1 ? entry.count + " · " : ""}
              {stateLabel(entry.status)}
            </small>
          </li>
        ))}
      </ol>
      {run.imports && <ImportProgress rows={Object.values(run.imports)} />}
    </details>
  );
}

export function ActiveWork({ studio, toolLabel }) {
  const run = studio.runProgress;
  const [now, setNow] = useState(Date.now);
  useEffect(() => {
    if (!run?.id) return;
    setNow(Date.now());
    const timer = setInterval(() => setNow(Date.now()), 1000);
    return () => clearInterval(timer);
  }, [run?.id]);
  if (!run || run.sessionID !== studio.session.id) return null;
  const activity = studio.activity.filter((entry) => entry.runID === run.id);
  const waiting = run.waitingSince !== undefined || !!studio.permissionRequest;
  const wait =
    run.waitMs + (run.waitingSince === undefined ? 0 : now - run.waitingSince);
  const current = activity.findLast(
    (entry) => entry.status === "running" && !entry.worker,
  );
  const activeStep = studio.session.plan?.find(
    (step) => step.status === "running",
  );
  return (
    <section className="work-card active-work" aria-label={t("Activity")}>
      <header>
        <strong>
          {run.team
            ? t("Ada team")
            : stateLabel(waiting ? "waiting" : "running")}
        </strong>
        <span>{duration(now - run.startedAt - wait)}</span>
      </header>
      {wait > 0 && <small>{t("Waiting time: {0}", duration(wait))}</small>}
      {activeStep && <strong>{activeStep.title}</strong>}
      {current && <p>{toolLabel(current.name)}</p>}
      {run.team && (
        <ul className="work-roles">
          {activity
            .filter((entry) => entry.worker)
            .map((entry) => (
              <li key={entry.id}>
                <span>
                  {roleLabel(entry.worker)} · {entry.step}
                </span>
                <small>
                  {stateLabel(entry.status)}
                  {entry.elapsed > 0 && " · " + duration(entry.elapsed)}
                </small>
              </li>
            ))}
        </ul>
      )}
      {activity.length > 0 && (
        <ActivityLog run={run} entries={activity} toolLabel={toolLabel} />
      )}
      {run.imports && <ImportProgress rows={Object.values(run.imports)} />}
    </section>
  );
}

export function PlanCard({ studio }) {
  const plan = studio.session.planProposal;
  const [editing, setEditing] = useState(false);
  const [draft, setDraft] = useState("");
  useEffect(() => {
    setEditing(false);
    setDraft("");
  }, [plan?.id]);
  if (!plan || ["dismissed", "superseded"].includes(plan.status)) return null;
  const canRun = ["ready", "blocked", "stopped"].includes(plan.status);
  const disabled =
    !proposalCurrent(studio, plan) ||
    studio.running ||
    studio.admitting ||
    !canRun;
  const parallel =
    studio.chatGPTPlan.local &&
    studio.config.localAgentLoop &&
    studio.config.localAgentTeam === true &&
    studio.billingMode === "chatgpt-plan" &&
    !studio.collab?.role;
  return (
    <section className="work-card">
      <header>
        <strong>{plan.goal}</strong>
        <span>
          {plan.status === "ready" ? t("Plan ready") : stateLabel(plan.status)}
        </span>
      </header>
      {plan.assumptions.length > 0 && <p>{plan.assumptions.join(" · ")}</p>}
      <ol>
        {plan.steps.map((step, i) => (
          <li key={i}>{step.title}</li>
        ))}
      </ol>
      {plan.later.length > 0 && (
        <p>
          {t("Later")}: {plan.later.join(" · ")}
        </p>
      )}
      {plan.team.length > 0 && (
        <>
          <header>
            <strong>{t("Ada team")}</strong>
            <span>
              {parallel ? t("Two parallel tasks") : t("Sequential work")}
            </span>
          </header>
          <ul className="work-roles">
            {plan.team.map((worker) => (
              <li key={worker.role}>
                <div>
                  <strong>{roleLabel(worker.role)}</strong> · {worker.task}
                  <small>
                    {worker.targets
                      .map((target) =>
                        worker.role === "scene"
                          ? studio.scene.entities.find(
                              ({ id }) => id === target,
                            )?.name || target
                          : target,
                      )
                      .join(", ")}
                  </small>
                </div>
              </li>
            ))}
          </ul>
        </>
      )}
      {editing && (
        <label>
          {t("What should change in the plan?")}
          <textarea
            value={draft}
            maxLength={1200}
            onChange={(event) => setDraft(event.target.value)}
          />
        </label>
      )}
      {canRun && (
        <footer>
          <Button
            disabled={studio.running || studio.admitting}
            onClick={() =>
              updateProposal(studio, plan.id, (entry) => {
                entry.status = "dismissed";
              })
            }
          >
            {t("Dismiss")}
          </Button>
          <Button
            disabled={disabled || (editing && !draft.trim())}
            onClick={
              editing
                ? act(() => runProposal(studio, plan.id, draft.trim()))
                : () => setEditing(true)
            }
          >
            {t("Edit plan")}
          </Button>
          <Button
            className="primary"
            disabled={disabled}
            onClick={act(() => runProposal(studio, plan.id))}
          >
            {plan.checkpoint ? t("Retry") : t("Run plan")}
          </Button>
        </footer>
      )}
      {canRun && !proposalCurrent(studio, plan) && (
        <small>{t("This plan refers to an earlier project revision.")}</small>
      )}
    </section>
  );
}

export function ImportProgress({ rows }) {
  const ready = rows.filter((entry) =>
    ["ready", "imported"].includes(entry.status),
  ).length;
  const bytes = rows.reduce(
    (total, entry) => total + Math.min(entry.bytes, entry.size),
    0,
  );
  const size = rows.reduce((total, entry) => total + entry.size, 0);
  return (
    <section className="work-card">
      <header>
        <strong>{t("Import into project")}</strong>
        <span>{t("{0} of {1} ready", ready, rows.length)}</span>
      </header>
      <progress
        aria-label={t("Download progress")}
        max={size || 1}
        {...(size ? { value: bytes } : {})}
      />
      <ul className="work-roles">
        {rows.map((entry) => (
          <li key={entry.path}>
            <span>{entry.title}</span>
            <small>
              {{
                queued: t("Queued"),
                downloading: t("Downloading"),
                verifying: t("Verifying"),
                ready: t("Verified"),
                imported: t("Imported"),
              }[entry.status] || stateLabel(entry.status)}
            </small>
          </li>
        ))}
      </ul>
    </section>
  );
}

export function StorePicker({ studio, surface, disabled }) {
  const [search, setSearch] = useState({});
  const [preview, showPreview] = useState(null);
  const dialog = useRef();
  const reply = storeReplyFor(studio, surface);
  useEffect(() => {
    if (preview && !dialog.current?.open) dialog.current?.showModal();
  }, [preview]);
  if (!reply) return null;
  const chosen = (i) =>
    surface.data.preset === "all" ||
    (surface.data.preset === "custom"
      ? !!surface.data["item" + i]
      : surface.data.preset === String(i));
  function edit(...values) {
    return studio.action(() => {
      if (surface.data.preset !== "custom") {
        const picks = storeGroups(reply)
          .flat()
          .filter(({ i }) => chosen(i));
        studio.editSurface(surface.id, surface.generation, "/preset", "custom");
        for (const { i } of picks)
          studio.editSurface(surface.id, surface.generation, "/item" + i, true);
      }
      for (const [path, value] of values)
        studio.editSurface(surface.id, surface.generation, path, value);
    });
  }
  let choice;
  try {
    choice = storeChoice(studio, surface);
  } catch {
    /* Invalid selections stay editable. */
  }
  return (
    <section className="work-card store-pick">
      <header>
        <strong>{t("What should we add to the scene?")}</strong>
        <span>{t("Ada Asset Store")}</span>
      </header>
      {storeGroups(reply).map((items, group) => {
        const { role } = items[0].entry;
        const selected = items.filter(({ i }) => chosen(i));
        const filter = search[role]?.trim().toLowerCase() || "";
        const visible = items.filter(
          ({ i, entry }) =>
            chosen(i) ||
            [entry.title, entry.author].some((value) =>
              value.toLowerCase().includes(filter),
            ),
        );
        return (
          <fieldset key={role} disabled={disabled}>
            <legend>
              {{
                player: t("Characters"),
                control_console: t("Terminals"),
                animated_gate: t("Gates"),
              }[role] || role.replaceAll("_", " ")}
            </legend>
            <label>
              {t("Filter models")}
              <input
                value={search[role] || ""}
                onChange={(event) =>
                  setSearch({ ...search, [role]: event.target.value })
                }
              />
            </label>
            {filter && (
              <Button
                onClick={act(() =>
                  studio.send(t("Find other Store models"), {
                    preserveDraft: true,
                    choiceSummary: t("Find other Store models"),
                    storeRefine: {
                      role,
                      query: filter.slice(0, 120),
                      draft: storeDraft(studio, surface),
                    },
                  }),
                )}
              >
                {t("Search again")}
              </Button>
            )}
            {!visible.length && <small>{t("No matching models")}</small>}
            <div className="store-options">
              {visible.map(({ entry, i }) => (
                <article key={entry.path} data-selected={chosen(i)}>
                  {!entry.path.endsWith(".wav") ? (
                    <button
                      type="button"
                      className="store-preview-button"
                      aria-label={t("Preview {0}", entry.title)}
                      onClick={() => showPreview(entry)}
                    >
                      <StoreMedia entry={entry} />
                    </button>
                  ) : (
                    <StoreMedia entry={entry} />
                  )}
                  <label className="store-option-label">
                    <input
                      type="checkbox"
                      checked={chosen(i)}
                      onChange={(event) =>
                        edit(["/item" + i, event.target.checked])
                      }
                    />
                    {entry.title}
                  </label>
                  <small>
                    <Link
                      href={
                        "https://store.adaengine.org/store/assets/" +
                        entry.storeID
                      }
                    >
                      {entry.author.replace(" (CC0 mirror)", "")} ·{" "}
                      {entry.license}
                    </Link>{" "}
                    · {Math.ceil(entry.size / 1024)} KB
                  </small>
                  <label>
                    {t("Notes")}{" "}
                    <input
                      value={surface.data["note" + i] || ""}
                      maxLength={240}
                      onChange={(event) =>
                        edit(["/note" + i, event.target.value])
                      }
                    />
                  </label>
                </article>
              ))}
            </div>
            <Button
              disabled={!selected.length}
              onClick={() =>
                edit(...selected.map(({ i }) => ["/item" + i, false]))
              }
            >
              {t("Skip")}
            </Button>
            {selected.length > 1 && (
              <label>
                {t("Use in scene")}
                <select
                  value={surface.data["primary" + group] || ""}
                  onChange={(event) =>
                    edit(["/primary" + group, event.target.value])
                  }
                >
                  <option value="">{t("Select…")}</option>
                  {selected.map(({ entry, i }) => (
                    <option key={i} value={i}>
                      {entry.title}
                    </option>
                  ))}
                </select>
              </label>
            )}
          </fieldset>
        );
      })}
      <footer>
        <Button
          className="primary"
          disabled={disabled || !choice}
          onClick={act(() =>
            studio.submitSurface(surface.id, surface.generation, "send"),
          )}
        >
          {choice
            ? t("Send selection ({0})", choice.entries.length)
            : t("Send selection")}
        </Button>
      </footer>
      <dialog
        ref={dialog}
        onClose={() => showPreview(null)}
        className="work-preview"
      >
        {preview && (
          <>
            <header>
              <strong>{preview.title}</strong>
              <Button onClick={() => dialog.current.close()}>
                {t("Close")}
              </Button>
            </header>
            <StoreMedia entry={preview} />
          </>
        )}
      </dialog>
    </section>
  );
}

export function PlaytestCard({ studio }) {
  const test = studio.session.playtest;
  const [capable, setCapable] = useState(false);
  useEffect(() => {
    let active = true;
    if (test && studio.preview.ready)
      testingCapabilities(studio).then((value) => {
        if (active) setCapable(!!value.playScenarios);
      });
    else setCapable(false);
    return () => {
      active = false;
    };
  }, [studio.preview.ready, test?.id]);
  if (!test || test.status === "dismissed") return null;
  const allowed =
    !studio.running &&
    !studio.admitting &&
    !studio.playing &&
    playtestCurrent(studio, test);
  return (
    <section className="work-card">
      <header>
        <strong>{t("Playtest")}</strong>
        <span>{stateLabel(test.status)}</span>
      </header>
      <ol>
        {test.steps.map((step, i) => (
          <li key={i}>{step}</li>
        ))}
      </ol>
      {test.report && (
        <p>
          {t(
            "Scenario checks passed: {0} of {1}",
            test.report.passed,
            test.report.total,
          )}
        </p>
      )}
      {test.report && (
        <small>{t("Project revision: {0}", test.report.revision)}</small>
      )}
      {test.report?.outcomes?.length > 0 && (
        <ul className="work-roles">
          {test.report.outcomes.map((item, index) => (
            <li key={index}>
              <span>{item.check}</span>
              <small>
                {item.status === "passed"
                  ? t("Works")
                  : item.status === "failed"
                    ? t("Issue")
                    : t("Pending")}
              </small>
            </li>
          ))}
        </ul>
      )}
      {test.waitMs > 0 && (
        <small>{t("Waiting time: {0}", duration(test.waitMs))}</small>
      )}
      {test.status === "done" && test.manual && (
        <p>
          {t(
            "Manual checks: {0} of {1}",
            Object.values(test.manual).filter(Boolean).length,
            test.steps.length,
          )}
        </p>
      )}
      <footer>
        <Button
          disabled={!allowed}
          onClick={() =>
            updatePlaytest(studio, test.id, (entry) => {
              entry.status = "dismissed";
            })
          }
        >
          {t("Later")}
        </Button>
        <Button
          disabled={!allowed || !capable}
          onClick={act(async () => {
            updatePlaytest(studio, test.id, (entry) => {
              entry.status = "running";
              delete entry.report;
            });
            try {
              await studio.send(
                t(
                  "Run Play scenarios and report measured results for this checklist.",
                ) +
                  "\n" +
                  test.steps.join("\n"),
                { preserveDraft: true, playtestID: test.id },
              );
            } finally {
              updatePlaytest(studio, test.id, (entry) => {
                if (entry.status === "running") entry.status = "blocked";
              });
            }
          })}
        >
          {t("Let Ada test")}
        </Button>
        <Button
          className="primary"
          disabled={!allowed}
          onClick={act(async () => {
            studio.manualPlaytest = {
              document: studio.document,
              sessionID: studio.session.id,
              id: test.id,
              startedAt: Date.now(),
            };
            updatePlaytest(studio, test.id, (entry) => {
              entry.status = "waiting";
            });
            await studio.play();
            if (studio.runtime === "error")
              studio.finishManualPlaytest("blocked");
          })}
        >
          {t("Play myself")}
        </Button>
      </footer>
    </section>
  );
}

export function GuidedPlaytest({ studio }) {
  const test = studio.session.playtest;
  const manual = studio.manualPlaytest;
  if (
    !studio.playing ||
    !test ||
    manual?.id !== test.id ||
    manual.document !== studio.document ||
    manual.sessionID !== studio.session.id ||
    !playtestCurrent(studio, test)
  )
    return null;
  const inputs = metadata(studio.snapshot).inputActions || [];
  return (
    <aside className="work-card guided-playtest" aria-label={t("Playtest")}>
      <header>
        <strong>{t("Playtest")}</strong>
        <Button
          icon="close"
          label={t("Close")}
          onClick={() => studio.finishManualPlaytest("ready")}
        />
      </header>
      {inputs.length > 0 && (
        <div className="work-bindings">
          {inputs.slice(0, 8).map((action) => (
            <span key={action.name}>
              <strong>{action.name}</strong>{" "}
              {action.bindings.map((binding, i) => {
                const [kind, value] = Object.entries(binding)[0] || [];
                return <kbd key={i}>{value?._0 ?? value?.name ?? kind}</kbd>;
              })}
            </span>
          ))}
        </div>
      )}
      <ol>
        {test.steps.map((step, i) => (
          <li key={i}>
            <label>
              {step}
              <select
                value={test.manual?.[i] || ""}
                onChange={(event) => {
                  const value = event.target.value;
                  updatePlaytest(studio, test.id, (entry) => {
                    (entry.manual ??= {})[i] = value;
                  });
                }}
              >
                <option value="">{t("Pending")}</option>
                <option value="passed">{t("Works")}</option>
                <option value="failed">{t("Issue")}</option>
              </select>
            </label>
          </li>
        ))}
      </ol>
      <label>
        {t("Notes")}
        <textarea
          value={test.note || ""}
          maxLength={500}
          onChange={(event) => {
            const note = event.target.value;
            updatePlaytest(studio, test.id, (entry) => {
              entry.note = note;
            });
          }}
        />
      </label>
      <footer>
        <Button
          className="primary"
          onClick={() => studio.finishManualPlaytest("done")}
        >
          {t("Done")}
        </Button>
      </footer>
    </aside>
  );
}

export function TeamFocus({ studio, surface }) {
  if (!studio.teamFocusCurrent) return null;
  const team = studio.teamScene;
  const entries = Object.entries(team.points);
  if (!entries.length && !team.follow) return null;
  const bounds = surface.current?.getBoundingClientRect();
  return (
    <>
      <label className="team-focus-control">
        <select
          aria-label={t("Scene camera")}
          value={team.follow || ""}
          onChange={(event) =>
            studio.followTeamRole(event.target.value || null)
          }
        >
          <option value="">{t("My view")}</option>
          {entries.map(([role]) => (
            <option value={role} key={role}>
              {t("Follow {0}", roleLabel(role))}
            </option>
          ))}
        </select>
      </label>
      {entries.map(([role, { target, point, camera }]) => {
        const entity = studio.scene.entities.find((item) => item.id === target);
        const line =
          camera && bounds
            ? [
                (point[0] - camera[0]) * bounds.width,
                (point[1] - camera[1]) * bounds.height,
              ]
            : null;
        return (
          <React.Fragment key={role}>
            {line && (
              <i
                className="team-focus-ray"
                aria-hidden="true"
                data-role={role}
                style={{
                  left: camera[0] * 100 + "%",
                  top: camera[1] * 100 + "%",
                  width: Math.hypot(...line),
                  transform: `rotate(${Math.atan2(line[1], line[0])}rad)`,
                }}
              />
            )}
            <span
              className="stage-badge team-focus-marker"
              data-role={role}
              style={{
                position: "absolute",
                left: point[0] * 100 + "%",
                top: point[1] * 100 + "%",
              }}
            >
              <Icon name="camera" size={14} /> {roleLabel(role)} ·{" "}
              {entity?.name}
            </span>
          </React.Fragment>
        );
      })}
    </>
  );
}
