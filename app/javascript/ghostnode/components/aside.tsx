// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode: optional right sidebar (stage R3, docs/PLAN.md section 6a): trends and the latest notifications,
// compact. Layout: sidebar | content | sidebar. The user setting `ghostnode.aside` ("on" | "off") is stored with
// the other web settings of the account (PUT /api/web/settings); without a setting the bar is shown by default
// when the content area is at least 1400 px wide.
import { useCallback, useEffect, useState } from "react";

import { FormattedMessage, useIntl } from "react-intl";

import { Link } from "react-router-dom";

import { changeSetting } from "@/mastodon/actions/settings";
import { apiRequestGet } from "@/mastodon/api";
import type { ApiNotificationJSON } from "@/mastodon/api_types/notifications";
import type { ApiHashtagJSON } from "@/mastodon/api_types/tags";
import { RelativeTimestamp } from "@/mastodon/components/relative_timestamp";
import { useAppDispatch, useAppSelector } from "@/mastodon/store";

/** Minimum width of the content area (without the left bar) for the default "on". */
export const ASIDE_DEFAULT_MIN_WIDTH = 1400;
const NAV_WIDTH = 288;
const NAV_WIDTH_COLLAPSED = 64;
const REFRESH_MS = 120_000;

/** Pure decision, tested: explicit setting wins, otherwise the content width decides. */
export function asideVisible(
  setting: unknown,
  viewportWidth: number,
  navCollapsed: boolean,
): boolean {
  if (setting === "on") return true;
  if (setting === "off") return false;
  const content =
    viewportWidth - (navCollapsed ? NAV_WIDTH_COLLAPSED : NAV_WIDTH);
  return content >= ASIDE_DEFAULT_MIN_WIDTH;
}

function useViewportWidth(): number {
  const [width, setWidth] = useState(() => window.innerWidth);
  useEffect(() => {
    const onResize = () => {
      setWidth(window.innerWidth);
    };
    window.addEventListener("resize", onResize);
    return () => {
      window.removeEventListener("resize", onResize);
    };
  }, []);
  return width;
}

export function useGhostAside(navCollapsed: boolean) {
  const dispatch = useAppDispatch();
  const setting = useAppSelector(
    (state) => state.settings.getIn(["ghostnode", "aside"]),
  );
  const width = useViewportWidth();
  const visible = asideVisible(setting, width, navCollapsed);
  const setVisible = useCallback(
    (value: boolean) => {
      dispatch(changeSetting(["ghostnode", "aside"], value ? "on" : "off"));
    },
    [dispatch],
  );
  return { visible, setVisible };
}

function useAsideData(enabled: boolean) {
  const [tags, setTags] = useState<ApiHashtagJSON[]>([]);
  const [notifications, setNotifications] = useState<ApiNotificationJSON[]>([]);

  useEffect(() => {
    if (!enabled) return undefined;
    const controller = new AbortController();
    const load = () => {
      apiRequestGet<ApiHashtagJSON[]>(
        "v1/trends/tags",
        { limit: 5 },
        { signal: controller.signal },
      )
        .then(setTags)
        .catch(() => undefined);
      apiRequestGet<ApiNotificationJSON[]>(
        "v1/notifications",
        { limit: 6 },
        { signal: controller.signal },
      )
        .then(setNotifications)
        .catch(() => undefined);
    };
    load();
    const timer = window.setInterval(load, REFRESH_MS);
    return () => {
      controller.abort();
      window.clearInterval(timer);
    };
  }, [enabled]);

  return { tags, notifications };
}

const NotificationText: React.FC<{ type: string; name: string }> = ({
  type,
  name,
}) => {
  const values = { name: <strong>{name}</strong> };
  switch (type) {
    case "follow":
      return (
        <FormattedMessage
          id="ghostnode.aside.notification.follow"
          defaultMessage="{name} follows you"
          values={values}
        />
      );
    case "follow_request":
      return (
        <FormattedMessage
          id="ghostnode.aside.notification.follow_request"
          defaultMessage="{name} asked to follow you"
          values={values}
        />
      );
    case "favourite":
      return (
        <FormattedMessage
          id="ghostnode.aside.notification.favourite"
          defaultMessage="{name} favourited your post"
          values={values}
        />
      );
    case "reblog":
      return (
        <FormattedMessage
          id="ghostnode.aside.notification.reblog"
          defaultMessage="{name} boosted your post"
          values={values}
        />
      );
    case "mention":
      return (
        <FormattedMessage
          id="ghostnode.aside.notification.mention"
          defaultMessage="{name} mentioned you"
          values={values}
        />
      );
    default:
      return (
        <FormattedMessage
          id="ghostnode.aside.notification.other"
          defaultMessage="{name}: new notification"
          values={values}
        />
      );
  }
};

export const GhostAside: React.FC<{ onHide: () => void }> = ({ onHide }) => {
  const intl = useIntl();
  const { tags, notifications } = useAsideData(true);

  return (
    <aside
      className="gn-aside"
      aria-label={intl.formatMessage({
        id: "ghostnode.aside.label",
        defaultMessage: "Sidebar",
      })}
    >
      <div className="gn-aside__bar">
        <button type="button" className="gn-aside__toggle" onClick={onHide}>
          <FormattedMessage
            id="ghostnode.aside.hide"
            defaultMessage="Hide sidebar"
          />
        </button>
      </div>

      <section className="gn-aside__card" aria-labelledby="gn-aside-trends">
        <h2 id="gn-aside-trends">
          <FormattedMessage
            id="ghostnode.aside.trends"
            defaultMessage="Trends"
          />
        </h2>
        {tags.length === 0 ? (
          <p className="gn-aside__empty">
            <FormattedMessage
              id="ghostnode.aside.trends_empty"
              defaultMessage="Nothing is trending right now."
            />
          </p>
        ) : (
          <ul>
            {tags.map((tag) => (
              <li key={tag.name}>
                <Link to={`/tags/${tag.name}`}>#{tag.name}</Link>
                <span className="gn-aside__meta">
                  <FormattedMessage
                    id="ghostnode.aside.people_today"
                    defaultMessage="{count, plural, one {# person} other {# people}} today"
                    values={{ count: Number(tag.history[0].accounts) }}
                  />
                </span>
              </li>
            ))}
          </ul>
        )}
      </section>

      <section
        className="gn-aside__card"
        aria-labelledby="gn-aside-notifications"
      >
        <h2 id="gn-aside-notifications">
          <FormattedMessage
            id="ghostnode.aside.notifications"
            defaultMessage="Latest notifications"
          />
        </h2>
        {notifications.length === 0 ? (
          <p className="gn-aside__empty">
            <FormattedMessage
              id="ghostnode.aside.notifications_empty"
              defaultMessage="No notifications yet."
            />
          </p>
        ) : (
          <ul>
            {notifications.map((n) => (
              <li key={n.id}>
                <Link to="/notifications">
                  <img src={n.account.avatar_static} alt="" loading="lazy" />
                  <span>
                    <NotificationText
                      type={n.type}
                      name={n.account.display_name || n.account.username}
                    />
                  </span>
                </Link>
                <span className="gn-aside__meta">
                  <RelativeTimestamp timestamp={n.created_at} />
                </span>
              </li>
            ))}
          </ul>
        )}
        <Link className="gn-aside__more" to="/notifications">
          <FormattedMessage
            id="ghostnode.aside.all_notifications"
            defaultMessage="All notifications"
          />
        </Link>
      </section>
    </aside>
  );
};

/** Slim strip (own grid track) with the button that brings the bar back; it never covers content. */
export const GhostAsideShowButton: React.FC<{ onShow: () => void }> = ({
  onShow,
}) => (
  <div className="gn-aside-rail">
    <button type="button" className="gn-aside-show" onClick={onShow}>
      <FormattedMessage
        id="ghostnode.aside.show"
        defaultMessage="Show sidebar"
      />
    </button>
  </div>
);
