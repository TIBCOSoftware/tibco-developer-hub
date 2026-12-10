/*
 * Copyright (c) 2023-2026. Cloud Software Group, Inc. All Rights Reserved. Confidential & Proprietary
 */

import { useCallback, useEffect, useState } from 'react';
import { useSearchParams } from 'react-router-dom';
import {
  configApiRef,
  SignInPageProps,
  useApi,
} from '@backstage/core-plugin-api';
import {
  Content,
  Header,
  InfoCard,
  Page,
  Progress,
  UserIdentity,
} from '@backstage/core-components';
import Button from '@material-ui/core/Button';
import Grid from '@material-ui/core/Grid';
import Typography from '@material-ui/core/Typography';
import { platformOIDCAuthApiRef } from '../../apis';

const provider = {
  id: 'tibco-control-plane',
  title: 'TIBCO® Control Plane',
  message: 'Sign in using TIBCO® Control Plane',
};

/**
 * Sign-in page for the TIBCO® Control Plane OIDC provider.
 *
 * The stock Backstage `SignInPage` with the `auto` prop renders the
 * intermediate sign-in card (with a "Sign In" button) and only *then* kicks
 * off the sign-in. With the experimental redirect flow enabled that sign-in is
 * a full-page redirect, so the card briefly flashes on screen before the
 * browser navigates away.
 *
 * This page instead shows only a loading spinner while the redirect happens,
 * and falls back to a manual sign-in card if sign-in fails (or the identity
 * provider returns an `error` query param) so the user is never stuck.
 */
export const ControlPlaneSignInPage = ({
  onSignInSuccess,
}: SignInPageProps) => {
  const authApi = useApi(platformOIDCAuthApiRef);
  const configApi = useApi(configApiRef);
  const [error, setError] = useState<Error | undefined>();
  const [searchParams] = useSearchParams();
  const errorParam = searchParams.get('error');

  const login = useCallback(
    async ({ fromUser }: { fromUser: boolean }) => {
      try {
        // Re-use an existing session if there is one (e.g. after the redirect
        // round-trip), otherwise start the sign-in which, with the redirect
        // flow, navigates away from this page.
        let identityResponse = await authApi.getBackstageIdentity({
          optional: true,
        });
        if (!identityResponse && (fromUser || !errorParam)) {
          identityResponse = await authApi.getBackstageIdentity({
            instantPopup: true,
          });
          // With the redirect flow the interactive request navigates away
          // before resolving, so reaching here with no identity means sign-in
          // actually failed; surface it as an error rather than spin forever.
          if (!identityResponse) {
            throw new Error('Sign-in did not return an identity.');
          }
        }
        if (!identityResponse) {
          return;
        }
        const profile = await authApi.getProfile();
        onSignInSuccess(
          UserIdentity.create({
            identity: identityResponse.identity,
            authApi,
            profile,
          }),
        );
      } catch (err) {
        setError(err as Error);
      }
    },
    [authApi, errorParam, onSignInSuccess],
  );

  useEffect(() => {
    if (errorParam) {
      setError(new Error(errorParam));
      return;
    }
    login({ fromUser: false });
    // Only run the automatic sign-in once on mount.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // While the redirect flow is in progress a spinner covers the brief window
  // before the browser navigates away; only surface the manual card on error.
  if (!error) {
    return <Progress />;
  }

  return (
    <Page themeId="home">
      <Header title={configApi.getString('app.title')} />
      <Content>
        <Grid container justifyContent="center" spacing={2}>
          <Grid item xs={12} sm={6} md={4}>
            <InfoCard
              variant="fullHeight"
              title={provider.title}
              actions={
                <Button
                  color="primary"
                  variant="outlined"
                  onClick={() => {
                    setError(undefined);
                    login({ fromUser: true });
                  }}
                >
                  Sign In
                </Button>
              }
            >
              <Typography variant="body1">{provider.message}</Typography>
              {error.name !== 'PopupRejectedError' && (
                <Typography variant="body1" color="error">
                  {error.message}
                </Typography>
              )}
            </InfoCard>
          </Grid>
        </Grid>
      </Content>
    </Page>
  );
};
