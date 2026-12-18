/*
 * Copyright (c) 2023-2026. Cloud Software Group, Inc. All Rights Reserved. Confidential & Proprietary
 */

import { screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { configApiRef } from '@backstage/core-plugin-api';
import {
  mockApis,
  renderInTestApp,
  TestApiProvider,
} from '@backstage/test-utils';
import { platformOIDCAuthApiRef } from '../../apis';
import { ControlPlaneSignInPage } from './SignInPage';

const identity = {
  type: 'user' as const,
  userEntityRef: 'user:default/jdoe',
  ownershipEntityRefs: ['user:default/jdoe'],
};

const identityResponse = { identity, token: 'token' };

const configApi = mockApis.config({
  data: { app: { title: 'Test Dev Hub' } },
});

function makeAuthApi(overrides: Partial<Record<string, jest.Mock>> = {}) {
  return {
    getBackstageIdentity: jest.fn(),
    getProfile: jest.fn().mockResolvedValue({ displayName: 'J Doe' }),
    getProfileInfo: jest.fn().mockResolvedValue({ displayName: 'J Doe' }),
    getCredentials: jest.fn().mockResolvedValue({ token: 'token' }),
    sessionState$: jest.fn(),
    signIn: jest.fn(),
    signOut: jest.fn(),
    ...overrides,
  } as any;
}

async function renderPage(
  authApi: ReturnType<typeof makeAuthApi>,
  onSignInSuccess = jest.fn(),
  routeEntries: string[] = ['/'],
) {
  await renderInTestApp(
    <TestApiProvider
      apis={[
        [platformOIDCAuthApiRef, authApi],
        [configApiRef, configApi],
      ]}
    >
      <ControlPlaneSignInPage onSignInSuccess={onSignInSuccess} />
    </TestApiProvider>,
    { routeEntries },
  );
  return onSignInSuccess;
}

describe('ControlPlaneSignInPage', () => {
  afterEach(() => jest.clearAllMocks());

  it('reuses an existing session without an interactive request', async () => {
    const authApi = makeAuthApi({
      getBackstageIdentity: jest.fn().mockResolvedValue(identityResponse),
    });
    const onSignInSuccess = await renderPage(authApi);

    await waitFor(() => expect(onSignInSuccess).toHaveBeenCalledTimes(1));
    // Only the optional (non-interactive) lookup should have run.
    expect(authApi.getBackstageIdentity).toHaveBeenCalledTimes(1);
    expect(authApi.getBackstageIdentity).toHaveBeenCalledWith({
      optional: true,
    });
  });

  it('starts the interactive sign-in when there is no session', async () => {
    const authApi = makeAuthApi({
      getBackstageIdentity: jest
        .fn()
        .mockResolvedValueOnce(undefined) // optional lookup
        .mockResolvedValueOnce(identityResponse), // interactive
    });
    const onSignInSuccess = await renderPage(authApi);

    await waitFor(() => expect(onSignInSuccess).toHaveBeenCalledTimes(1));
    expect(authApi.getBackstageIdentity).toHaveBeenNthCalledWith(2, {
      instantPopup: true,
    });
    // While the redirect is in flight only the spinner is shown.
    expect(screen.queryByText('Sign in using TIBCO® Control Plane')).toBeNull();
  });

  it('shows the manual card without redirecting when an error param is present', async () => {
    const authApi = makeAuthApi({
      getBackstageIdentity: jest.fn().mockResolvedValue(undefined),
    });
    await renderPage(authApi, jest.fn(), ['/?error=access_denied']);

    await waitFor(() =>
      expect(screen.getByText('access_denied')).toBeInTheDocument(),
    );
    // No interactive sign-in should be triggered automatically on error.
    expect(authApi.getBackstageIdentity).not.toHaveBeenCalled();
    expect(screen.getByRole('button', { name: 'Sign In' })).toBeInTheDocument();
  });

  it('surfaces a manual card instead of an endless spinner when the interactive request returns no identity', async () => {
    const authApi = makeAuthApi({
      getBackstageIdentity: jest.fn().mockResolvedValue(undefined),
    });
    await renderPage(authApi);

    await waitFor(() =>
      expect(
        screen.getByText('Sign-in did not return an identity.'),
      ).toBeInTheDocument(),
    );
    expect(screen.getByRole('button', { name: 'Sign In' })).toBeInTheDocument();
  });

  it('shows the error message when sign-in throws', async () => {
    const authApi = makeAuthApi({
      getBackstageIdentity: jest
        .fn()
        .mockRejectedValue(new Error('network down')),
    });
    await renderPage(authApi);

    await waitFor(() =>
      expect(screen.getByText('network down')).toBeInTheDocument(),
    );
    expect(screen.getByRole('button', { name: 'Sign In' })).toBeInTheDocument();
  });

  it('retries sign-in when the manual Sign In button is clicked', async () => {
    const getBackstageIdentity = jest
      .fn()
      .mockRejectedValueOnce(new Error('first failure')) // auto attempt (optional)
      .mockResolvedValueOnce(undefined) // retry: optional lookup
      .mockResolvedValueOnce(identityResponse); // retry: interactive
    const authApi = makeAuthApi({ getBackstageIdentity });
    const onSignInSuccess = await renderPage(authApi);

    await waitFor(() =>
      expect(screen.getByText('first failure')).toBeInTheDocument(),
    );

    await userEvent.click(screen.getByRole('button', { name: 'Sign In' }));

    await waitFor(() => expect(onSignInSuccess).toHaveBeenCalledTimes(1));
  });
});
