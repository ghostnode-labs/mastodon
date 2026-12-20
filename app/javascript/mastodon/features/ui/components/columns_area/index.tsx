import { useCallback, useRef } from 'react';

import classNames from 'classnames';

import { ComposeButton } from '@/mastodon/features/compose/trigger';
import { NavigationPanel } from '@/mastodon/features/navigation_panel';
import { MobileNavigation } from '@/mastodon/features/navigation_panel/mobile_nav';
import { useScrollSensor } from '@/mastodon/hooks/useScrollSensor';
import { useStorageState } from '@/mastodon/hooks/useStorage';
import { useIdentity } from '@/mastodon/identity_context';
import {
  GhostAside,
  GhostAsideShowButton,
  useGhostAside,
} from '@/ghostnode/components/aside'; // GhostNode fork: optional right sidebar
import { Footer } from 'mastodon/features/custom_homepage/components/footer';

import { useBreakpoint } from '../../hooks/useBreakpoint';

import { MultiColumnContent } from './multi_column_content';
import classes from './styles.module.scss';
import multiColClasses from './styles_multi_column.module.scss';

export const ColumnsArea: React.FC<{
  singleColumn?: boolean;
  minimalShell?: boolean;
  children: React.ReactElement | React.ReactElement[];
  ref?: React.Ref<HTMLDivElement>;
}> = ({ children, minimalShell, singleColumn, ref }) => {
  const isMobile = useBreakpoint('openable');

  const { accountId, signedIn } = useIdentity();
  const shouldFocusToggleButtonRef = useRef(false);
  const [isSidebarCollapsed, setIsSidebarCollapsed] = useStorageState<boolean>(
    `navigation-sidebar-collapsed${singleColumn ? '' : '-multi-column'}`,
    singleColumn ? false : true,
    { prefix: accountId },
  );
  const toggleIsCollapsed = useCallback(() => {
    shouldFocusToggleButtonRef.current = true;
    setIsSidebarCollapsed(!isSidebarCollapsed);
  }, [isSidebarCollapsed, setIsSidebarCollapsed]);

  const multiColScrollSensor = useScrollSensor();
  // GhostNode fork (R3): optional right sidebar (trends, notifications) in the single-column layout
  const ghostAside = useGhostAside(isSidebarCollapsed);
  const { setVisible: setAsideVisible } = ghostAside;
  const showGhostAside = signedIn && !isMobile && ghostAside.visible;
  // 'rail' = bar hidden: a slim strip with the show button keeps its own track, so it never covers content
  const asideState = showGhostAside ? 'on' : signedIn && !isMobile ? 'rail' : 'off';
  const hideAside = useCallback(() => {
    setAsideVisible(false);
  }, [setAsideVisible]);
  const showAside = useCallback(() => {
    setAsideVisible(true);
  }, [setAsideVisible]);

  if (minimalShell) {
    return (
      <div ref={ref} className={classNames(classes.root, classes.rootMinimal)}>
        {isMobile && <MobileNavigation />}
        <div className={classes.main}>
          <div>{children}</div>

          <Footer />
        </div>
      </div>
    );
  }

  if (singleColumn) {
    return (
      <div
        ref={ref}
        className={classes.root}
        data-collapsed={isSidebarCollapsed}
        data-gn-aside={asideState} // GhostNode fork
      >
        <div className={classes.navigationWrapper}>
          <NavigationPanel
            collapsed={isSidebarCollapsed}
            onToggleCollapsed={toggleIsCollapsed}
            shouldFocusToggleButtonRef={shouldFocusToggleButtonRef}
          />
        </div>
        {isMobile ? <MobileNavigation /> : <ComposeButton />}

        <main className={classes.main}>{children}</main>
        {/* GhostNode fork (R3): right sidebar, only next to the left bar (not on phones) */}
        {signedIn &&
          !isMobile &&
          (ghostAside.visible ? (
            <GhostAside onHide={hideAside} />
          ) : (
            <GhostAsideShowButton onShow={showAside} />
          ))}
      </div>
    );
  }

  return (
    <div
      ref={ref}
      className={multiColClasses.root}
      data-collapsed={isSidebarCollapsed}
    >
      <div
        className={multiColClasses.navigationWrapper}
        data-is-scrolled={!multiColScrollSensor.isInViewport}
      >
        <NavigationPanel
          multiColumn
          collapsed={isSidebarCollapsed}
          onToggleCollapsed={toggleIsCollapsed}
          shouldFocusToggleButtonRef={shouldFocusToggleButtonRef}
        />
      </div>
      <ComposeButton />
      <main className={multiColClasses.main}>
        {multiColScrollSensor.sensor}
        <MultiColumnContent>{children}</MultiColumnContent>
      </main>
    </div>
  );
};
