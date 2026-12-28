import React from "react";
import { t } from "../localization.js";
import { Button, Icon } from "./controls.jsx";
import { Menu, MenuItem } from "./menu.jsx";

export function ProjectRunControls({ playing, onRun, onStop }) {
  return (
    <>
      <Menu
        label={t("Run Destination")}
        className="run-destination"
        align="end"
        disabled={playing}
        trigger={
          <>
            <span>{t("This browser")}</span>
            <Icon name="down" size={14} />
          </>
        }
      >
        {(close) => (
          <MenuItem
            icon="check"
            className="menu-item run-destination-choice"
            aria-current="true"
            onSelect={() => close()}
          >
            {t("This browser")}
          </MenuItem>
        )}
      </Menu>
      <Button
        className="primary"
        icon={playing ? "stop" : "play"}
        onClick={playing ? onStop : onRun}
      >
        {playing ? t("Stop") : t("Run")}
      </Button>
    </>
  );
}
