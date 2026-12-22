import React from "react";
import { t, currentLanguage } from "../localization.js";
import { creditScale } from "../ai-credits.js";
import { studio } from "./state.js";
import { Menu } from "./menu.jsx";
import { AICredits } from "./ai-credits.jsx";

/** Remaining Ada AI credits; other providers spend nothing of ours. */
export function CreditsChip() {
  const s = studio;
  const balance = s.aiBalance;
  if (s.billingMode !== "ada" || !s.account || !balance) return null;
  const whole = (value) =>
    Math.floor(value / creditScale).toLocaleString(currentLanguage());
  const full = t(
    "{0} / {1} credits",
    whole(balance.available),
    whole(balance.allowance),
  );
  return (
    <Menu
      label={`${t("Ada AI credits")}: ${full}`}
      className={`credits-chip ${Math.floor(balance.available / creditScale) ? "" : "empty"}`}
      popup="dialog"
      align="end"
      width={20}
      icon="spark"
      trigger={
        <>
          <span className="credits-full">{full}</span>
          <span className="credits-short">{whole(balance.available)}</span>
        </>
      }
    >
      {() => <AICredits details />}
    </Menu>
  );
}
