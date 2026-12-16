/*
 * This file is part of Edgehog.
 *
 * Copyright 2026 SECO Mind Srl
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *    http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 *
 * SPDX-License-Identifier: Apache-2.0
 */

import compact from "lodash/compact";
import {
  type ReactNode,
  Suspense,
  useCallback,
  useEffect,
  useMemo,
  useState,
} from "react";
import { Alert, Card, Table } from "react-bootstrap";
import { ErrorBoundary } from "react-error-boundary";
import { FormattedMessage } from "react-intl";
import {
  graphql,
  type PreloadedQuery,
  useMutation,
  usePreloadedQuery,
  useQueryLoader,
  useSubscription,
} from "react-relay";
import { useParams } from "react-router-dom";

import type { PublicKey_deletePublicKey_Mutation } from "@/api/__generated__/PublicKey_deletePublicKey_Mutation.graphql";
import type {
  PublicKey_publicKey_Query,
  PublicKey_publicKey_Query$data,
} from "@/api/__generated__/PublicKey_publicKey_Query.graphql";
import type { PublicKey_publicKeyCampaigns_Subscription } from "@/api/__generated__/PublicKey_publicKeyCampaigns_Subscription.graphql";
import type { PublicKey_publicKeyEvents_Subscription } from "@/api/__generated__/PublicKey_publicKeyEvents_Subscription.graphql";
import type { PublicKey_updatePublicKey_Mutation } from "@/api/__generated__/PublicKey_updatePublicKey_Mutation.graphql";

import PolicyTypeBadge from "@/components/security/policy-type-badge/PolicyTypeBadge";
import Center from "@/components/ui/center/Center";
import DeleteModal from "@/components/ui/delete-modal/DeleteModal";
import Page from "@/components/ui/page/Page";
import Result from "@/components/ui/result/Result";
import Spinner from "@/components/ui/spinner/Spinner";
import Stack from "@/components/ui/stack/Stack";
import UpdatePublicKeyForm from "@/forms/UpdatePublicKey";
import type { PublicKeyUpdateFormData } from "@/forms/validation";
import { Link, Route, useNavigate } from "@/Navigation";

const PUBLIC_KEY_QUERY = graphql`
  query PublicKey_publicKey_Query($publicKeyId: ID!) {
    publicKey(id: $publicKeyId) {
      id
      fingerprint
      inDeletion
      hasActiveCampaign
      imagePolicies(first: 250) {
        edges {
          node {
            id
            repository
            type
          }
        }
      }
      ...UpdatePublicKey_publicKey_Fragment
    }
  }
`;

const UPDATE_PUBLIC_KEY_MUTATION = graphql`
  mutation PublicKey_updatePublicKey_Mutation(
    $publicKeyId: ID!
    $input: UpdatePublicKeyInput!
  ) {
    updatePublicKey(id: $publicKeyId, input: $input) {
      result {
        id
        label
        ...UpdatePublicKey_publicKey_Fragment
      }
    }
  }
`;

const DELETE_PUBLIC_KEY_MUTATION = graphql`
  mutation PublicKey_deletePublicKey_Mutation($publicKeyId: ID!) {
    deletePublicKey(id: $publicKeyId) {
      result {
        id
        inDeletion
      }
    }
  }
`;

const PUBLIC_KEY_EVENTS_SUBSCRIPTION = graphql`
  subscription PublicKey_publicKeyEvents_Subscription {
    publicKey {
      updated {
        id
        label
        inDeletion
        hasActiveCampaign
      }
      destroyed
    }
  }
`;

const PUBLIC_KEY_CAMPAIGNS_SUBSCRIPTION = graphql`
  subscription PublicKey_publicKeyCampaigns_Subscription {
    publicKeyCampaigns {
      updated {
        id
        status
      }
    }
  }
`;

interface PublicKeyContentProps {
  publicKey: NonNullable<PublicKey_publicKey_Query$data["publicKey"]>;
  onRefresh: () => void;
}

const PublicKeyContent = ({ publicKey, onRefresh }: PublicKeyContentProps) => {
  const navigate = useNavigate();
  const [showDeleteModal, setShowDeleteModal] = useState(false);
  const [errorFeedback, setErrorFeedback] = useState<ReactNode>(null);

  const { publicKeyId = "" } = useParams();

  useSubscription<PublicKey_publicKeyEvents_Subscription>(
    useMemo(
      () => ({
        subscription: PUBLIC_KEY_EVENTS_SUBSCRIPTION,
        variables: {},
        onNext: (response) => {
          if (response?.publicKey?.destroyed === publicKey.id) {
            navigate({ route: Route.publicKeys });
          }
        },
      }),
      [publicKey.id, navigate],
    ),
  );

  useSubscription<PublicKey_publicKeyCampaigns_Subscription>(
    useMemo(
      () => ({
        subscription: PUBLIC_KEY_CAMPAIGNS_SUBSCRIPTION,
        variables: {},
        onNext: (response) => {
          if (response?.publicKeyCampaigns?.updated?.status === "FINISHED") {
            onRefresh();
          }
        },
      }),
      [onRefresh],
    ),
  );

  const referencingPolicies = useMemo(
    () => compact(publicKey.imagePolicies.edges?.map((edge) => edge?.node)),
    [publicKey.imagePolicies.edges],
  );

  const [deletePublicKey, isDeletingPublicKey] =
    useMutation<PublicKey_deletePublicKey_Mutation>(DELETE_PUBLIC_KEY_MUTATION);

  const handleDeletePublicKey = useCallback(() => {
    deletePublicKey({
      variables: { publicKeyId },
      onCompleted(_data, errors) {
        if (!errors || errors.length === 0 || errors[0].code === "not_found") {
          return navigate({ route: Route.publicKeys });
        }

        const feedback = errors
          .map(({ fields, message }) =>
            fields.length ? `${fields.join(" ")} ${message}` : message,
          )
          .join(". \n");
        setErrorFeedback(feedback);
        setShowDeleteModal(false);
      },
      onError() {
        setErrorFeedback(
          <FormattedMessage
            id="pages.PublicKey.deletionErrorFeedback"
            defaultMessage="Could not delete the Public Key, please try again."
          />,
        );
        setShowDeleteModal(false);
      },
    });
  }, [deletePublicKey, publicKeyId, navigate]);

  const [updatePublicKey, isUpdatingPublicKey] =
    useMutation<PublicKey_updatePublicKey_Mutation>(UPDATE_PUBLIC_KEY_MUTATION);

  const handleUpdatePublicKey = useCallback(
    (data: PublicKeyUpdateFormData, onSuccess?: () => void) => {
      updatePublicKey({
        variables: {
          publicKeyId,
          input: { label: data.label.trim() || null },
        },
        onCompleted(_data, errors) {
          if (errors) {
            const feedback = errors
              .map(({ fields, message }) =>
                fields.length ? `${fields.join(" ")} ${message}` : message,
              )
              .join(". \n");
            return setErrorFeedback(feedback);
          }
          setErrorFeedback(null);
          onSuccess?.();
        },
        onError() {
          setErrorFeedback(
            <FormattedMessage
              id="pages.PublicKey.updateErrorFeedback"
              defaultMessage="Could not update the Public Key, please try again."
            />,
          );
        },
      });
    },
    [updatePublicKey, publicKeyId],
  );

  return (
    <Page>
      <Page.Header title={publicKey.fingerprint} />
      <Page.Main>
        <Stack gap={3}>
          <Alert
            show={!!errorFeedback}
            variant="danger"
            onClose={() => setErrorFeedback(null)}
            dismissible
          >
            {errorFeedback}
          </Alert>

          {publicKey.inDeletion && (
            <Alert variant="warning" className="mb-0">
              {publicKey.hasActiveCampaign ? (
                <FormattedMessage
                  id="pages.PublicKey.inDeletionActiveBanner"
                  defaultMessage="This public key is currently being removed from devices by an unset campaign. It will be permanently deleted once the campaign finishes."
                />
              ) : (
                <FormattedMessage
                  id="pages.PublicKey.inDeletionRetryBanner"
                  defaultMessage="This public key is marked for deletion, but no unset campaign is currently running. Check Security Campaigns or retry deletion below."
                />
              )}
            </Alert>
          )}

          {!publicKey.inDeletion && publicKey.hasActiveCampaign && (
            <Alert variant="info" className="mb-0">
              <FormattedMessage
                id="pages.PublicKey.activeCampaignBanner"
                defaultMessage="An active campaign is currently syncing this public key to devices. Editing and deletion are disabled until it completes."
              />
            </Alert>
          )}

          <Card className="gap-2 border-0 shadow-sm p-4">
            <UpdatePublicKeyForm
              publicKeyRef={publicKey}
              isLoading={isUpdatingPublicKey}
              hasReferencingPolicies={referencingPolicies.length > 0}
              onSubmit={handleUpdatePublicKey}
              onDelete={() => setShowDeleteModal(true)}
            />
          </Card>

          {referencingPolicies.length > 0 && (
            <Card className="gap-2 border-0 shadow-sm p-4">
              <h5 className="mb-3">
                <FormattedMessage
                  id="pages.PublicKey.referencingPoliciesTitle"
                  defaultMessage="Referenced by Image Policies"
                />
              </h5>
              <Table responsive hover className="mb-0">
                <thead>
                  <tr>
                    <th>
                      <FormattedMessage
                        id="pages.PublicKey.referencingPoliciesRepositoryCol"
                        defaultMessage="Repository"
                      />
                    </th>
                    <th>
                      <FormattedMessage
                        id="pages.PublicKey.referencingPoliciesTypeCol"
                        defaultMessage="Type"
                      />
                    </th>
                  </tr>
                </thead>
                <tbody>
                  {referencingPolicies.map((policy) => (
                    <tr key={policy.id}>
                      <td>
                        <Link
                          route={Route.imagePoliciesEdit}
                          params={{ imagePolicyId: policy.id }}
                        >
                          {policy.repository}
                        </Link>
                      </td>
                      <td>
                        <PolicyTypeBadge type={policy.type} />
                      </td>
                    </tr>
                  ))}
                </tbody>
              </Table>
            </Card>
          )}
        </Stack>

        {showDeleteModal && (
          <DeleteModal
            confirmText={publicKey.fingerprint}
            onCancel={() => setShowDeleteModal(false)}
            onConfirm={handleDeletePublicKey}
            isDeleting={isDeletingPublicKey}
            title={
              <FormattedMessage
                id="pages.PublicKey.deleteModal.title"
                defaultMessage="Delete Public Key"
              />
            }
          >
            <p>
              <FormattedMessage
                id="pages.PublicKey.deleteModal.description"
                defaultMessage="This will mark <bold>{fingerprint}</bold> for deletion and start a fleet-wide unset campaign to remove it from devices. Once the campaign finishes, the public key will be permanently deleted."
                values={{
                  fingerprint: publicKey.fingerprint,
                  bold: (chunks) => <strong>{chunks}</strong>,
                }}
              />
            </p>
          </DeleteModal>
        )}
      </Page.Main>
    </Page>
  );
};

interface PublicKeyWrapperProps {
  publicKeyQuery: PreloadedQuery<PublicKey_publicKey_Query>;
  onRefresh: () => void;
}

const PublicKeyWrapper = ({
  publicKeyQuery,
  onRefresh,
}: PublicKeyWrapperProps) => {
  const { publicKey } = usePreloadedQuery<PublicKey_publicKey_Query>(
    PUBLIC_KEY_QUERY,
    publicKeyQuery,
  );

  if (!publicKey) {
    return (
      <Result.NotFound
        title={
          <FormattedMessage
            id="pages.PublicKey.publicKeyNotFound.title"
            defaultMessage="Public Key not found."
          />
        }
      >
        <Link route={Route.publicKeys}>
          <FormattedMessage
            id="pages.PublicKey.publicKeyNotFound.message"
            defaultMessage="Return to the Public Keys list."
          />
        </Link>
      </Result.NotFound>
    );
  }

  return <PublicKeyContent publicKey={publicKey} onRefresh={onRefresh} />;
};

const PublicKeyPage = () => {
  const { publicKeyId = "" } = useParams();

  const [publicKeyQuery, getPublicKey] =
    useQueryLoader<PublicKey_publicKey_Query>(PUBLIC_KEY_QUERY);

  const fetchPublicKey = useCallback(() => {
    getPublicKey({ publicKeyId }, { fetchPolicy: "network-only" });
  }, [getPublicKey, publicKeyId]);

  useEffect(fetchPublicKey, [fetchPublicKey]);

  return (
    <Suspense
      fallback={
        <Center data-testid="page-loading">
          <Spinner />
        </Center>
      }
    >
      <ErrorBoundary
        FallbackComponent={({ resetErrorBoundary }) => (
          <Center data-testid="page-error">
            <Page.LoadingError onRetry={resetErrorBoundary} />
          </Center>
        )}
        onReset={fetchPublicKey}
      >
        {publicKeyQuery && (
          <PublicKeyWrapper
            publicKeyQuery={publicKeyQuery}
            onRefresh={fetchPublicKey}
          />
        )}
      </ErrorBoundary>
    </Suspense>
  );
};

export default PublicKeyPage;
