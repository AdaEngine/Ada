import React, { memo, useEffect, useId, useState } from "react";
import { t } from "../localization.js";
import "./startup-world.css";

const pines = new Set([0, 2, 4, 10, 12, 13, 24, 31, 34, 41, 45, 54]);

function Tile({ row, col, id }) {
  const depth = row + col,
    index = row * 10 + col;
  const river =
    (row === 3 && col < 3) || (row === 2 && col >= 2) || index === 15;
  const height = river
    ? 13
    : 19 + Math.round(4 * Math.sin(row * 4 + col)) + (depth < 3 ? 10 : 0);
  const x = (row - col) * 25,
    y = (depth - 5) * 12 + 16 - height;
  return (
    <g transform={`translate(${x} ${y})`}>
      <g className="island-tile" style={{ animationDelay: depth * 72 + "ms" }}>
        <path
          d={`M-25 0L0 12v${height}l-25 -12Z`}
          fill={river ? "#31577a" : "#5f569f"}
        />
        <path
          d={`M25 0L0 12v${height}l25 -12Z`}
          fill={river ? "#274563" : "#473f7d"}
        />
        <path
          d="M0 -12L25 0L0 12L-25 0Z"
          fill={
            river ? "#6699c4" : depth % 3 === 0 ? "#aaa0ef" : `url(#${id}-soil)`
          }
        />
        {river && (
          <path
            className="island-ripple"
            style={{ animationDelay: -depth * 0.28 + "s" }}
            d="M-10 0l8 3m4 -6l6 2"
            stroke="#d4eaff"
          />
        )}
        {pines.has(index) && (
          <use
            href={`#${id}-pine`}
            transform={`scale(${depth < 3 ? 1.34 : 0.7 + (depth % 4) * 0.11})`}
          />
        )}
        {index === 11 && (
          <g>
            <path d="M-17 -23L0 -33L17 -23V0L0 8L-17 0Z" fill="#ede3d2" />
            <path d="M0 8V-14L17 -23V0Z" fill="#ad8c85" />
            <path
              d="M-21 -20L-8 -44L12 -53L24 -29L3 -18L-8 -41Z"
              fill="#ecaa72"
            />
            <path d="M-8 -44L3 -18L24 -29L12 -53Z" fill="#ce7857" />
            <path d="M-13 2V-12L-6 -9V5Z" fill="#544561" />
            <path
              className="island-window"
              d="M5 -12L13 -16V-7L5 -3Z"
              fill="#fff1a4"
            />
          </g>
        )}
      </g>
    </g>
  );
}

// Paint back to front once. Updating a byte count must not rebuild the artwork.
const Island = memo(function Island() {
  const id = useId();
  const tiles = [];
  for (let depth = 0; depth <= 10; depth++) {
    for (let row = Math.max(0, depth - 5); row <= Math.min(depth, 5); row++) {
      const col = depth - row;
      tiles.push(<Tile key={row * 10 + col} row={row} col={col} id={id} />);
    }
  }
  return (
    <svg
      className="startup-world"
      aria-hidden="true"
      viewBox="-200 -150 400 270"
    >
      <defs>
        <linearGradient id={id + "-soil"} x2=".8" y2="1">
          <stop stopColor="#b6a6ef" />
          <stop offset="1" stopColor="#786de5" />
        </linearGradient>
        <g id={id + "-pine"}>
          <path d="M-2 0v-13h4V0" fill="#604854" />
          <path d="M0 -46L-13 -9L0 -4L13 -9Z" fill="#508783" />
          <path d="M0 -46L-13 -9L0 -4Z" fill="#8bbda0" />
          <path d="M0 -48L-10 -20L0 -16L10 -20Z" fill="#65a497" />
          <path d="M0 -48L-10 -20L0 -16Z" fill="#a2d2b3" />
        </g>
      </defs>
      {Array.from({ length: 28 }, (_, i) => (
        <circle
          key={i}
          cx={Math.round(155 * Math.cos(i * 11))}
          cy={Math.round(80 * Math.sin(i * 17)) - 10}
          r={i % 4 ? 0.7 : 1.4}
          fill="#b6a6ef"
        />
      ))}
      {tiles}
    </svg>
  );
});

export function StartupWorld({ preview }) {
  const [progress, setProgress] = useState(preview.startup);
  useEffect(() => {
    let frame;
    const update = () => {
      if (frame === undefined)
        frame = requestAnimationFrame(() => {
          frame = undefined;
          setProgress(preview.startup);
        });
    };
    preview.onStartup = update;
    setProgress(preview.startup);
    return () => {
      preview.onStartup = null;
      cancelAnimationFrame(frame);
    };
  }, [preview]);
  const { phase, completed, total } = progress ?? {};
  const label =
    {
      engine: t("Downloading engine"),
      graphics: t("Setting up graphics"),
      resources: t("Loading scene resources"),
      frame: t("Preparing the first frame"),
    }[phase] ?? t("Opening the scene");
  const count =
    total &&
    (phase === "engine"
      ? Math.floor((completed * 100) / total) + "%"
      : t("{0} of {1}", completed, total));
  return (
    <div className="runtime-loading startup-screen">
      <Island />
      <h3>{t("Starting AdaEngine…")}</h3>
      <div
        className="startup-track"
        role="progressbar"
        aria-label={label}
        aria-valuenow={completed}
        aria-valuemax={total}
      >
        <span
          style={total ? { width: (completed * 100) / total + "%" } : undefined}
        />
      </div>
      <p>
        <span role="status">{label}</span>
        {count && <span aria-hidden="true"> · {count}</span>}
      </p>
      <p className="startup-note">{t("You can keep working in the editor.")}</p>
    </div>
  );
}
