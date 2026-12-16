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

import {
  type ReactNode,
  Suspense,
  useCallback,
  useEffect,
  useMemo,
  useState,
} from "react";
import { Alert, Card } from "react-bootstrap";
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

import type { ImagePolicy_deleteImagePolicy_Mutation } from "@/api/__generated__/ImagePolicy_deleteImagePolicy_Mutation.graphql";
import type {
  ImagePolicy_imagePolicy_Query,
  ImagePolicy_imagePolicy_Query$data,
} from "@/api/__generated__/ImagePolicy_imagePolicy_Query.graphql";
import type { ImagePolicy_imagePolicyCampaigns_Subscription } from "@/api/__generated__/ImagePolicy_imagePolicyCampaigns_Subscription.graphql";
import type { ImagePolicy_imagePolicyEvents_Subscription } from "@/api/__generated__/ImagePolicy_imagePolicyEvents_Subscription.graphql";
import type { ImagePolicy_updateImagePolicy_Mutation } from "@/api/__generated__/ImagePolicy_updateImagePolicy_Mutation.graphql";

import Center from "@/components/ui/center/Center";
import DeleteModal from "@/components/ui/delete-modal/DeleteModal";
import Page from "@/components/ui/page/Page";
import Result from "@/components/ui/result/Result";
import Spinner from "@/components/ui/spinner/Spinner";
import Stack from "@/components/ui/stack/Stack";
import UpdateImagePolicyForm from "@/forms/UpdateImagePolicy";
import type { ImagePolicyUpdateFormData } from "@/forms/validation";
import { type Option, usePublicKeyOptions } from "@/hooks/options";
import { Link, Route, useNavigate } from "@/Navigation";

const IMAGE_POLICY_QUERY = graphql`
  query ImagePolicy_imagePolicy_Query($imagePolicyId: ID!) {
    imagePolicy(id: $imagePolicyId) {
      id
      repository
      inDeletion
      hasActiveCampaign
      ...UpdateImagePolicy_imagePolicy_Fragment
    }
    ...hooks_PublicKeysOptionsFragment
  }
`;

const UPDATE_IMAGE_POLICY_MUTATION = graphql`
  mutation ImagePolicy_updateImagePolicy_Mutation(
    $imagePolicyId: ID!
    $input: UpdateImagePolicyInput!
  ) {
    updateImagePolicy(id: $imagePolicyId, input: $input) {
      result {
        id
        repository
        type
        inDeletion
        hasActiveCampaign
        ...UpdateImagePolicy_imagePolicy_Fragment
      }
    }
  }
`;

const DELETE_IMAGE_POLICY_MUTATION = graphql`
  mutation ImagePolicy_deleteImagePolicy_Mutation($imagePolicyId: ID!) {
    deleteImagePolicy(id: $imagePolicyId) {
      result {
        id
        inDeletion
      }
    }
  }
`;

const IMAGE_POLICY_EVENTS_SUBSCRIPTION = graphql`
  subscription ImagePolicy_imagePolicyEvents_Subscription {
    imagePolicy {
      updated {
        id
        type
        inDeletion
        hasActiveCampaign
        publicKey {
          id
          fingerprint
        }
      }
      destroyed
    }
  }
`;

const IMAGE_POLICY_CAMPAIGNS_SUBSCRIPTION = graphql`
  subscription ImagePolicy_imagePolicyCampaigns_Subscription {
    imagePolicyCampaigns {
      updated {
        id
        status
      }
    }
  }
`;

interface ImagePolicyContentProps {
  imagePolicy: NonNullable<ImagePolicy_imagePolicy_Query$data["imagePolicy"]>;
  publicKeyOptions: readonly Option[];
  onRefresh: () => void;
}

const ImagePolicyContent = ({
  imagePolicy,
  publicKeyOptions,
  onRefresh,
}: ImagePolicyContentProps) => {
  const navigate = useNavigate();
  const [showDeleteModal, setShowDeleteModal] = useState(false);
  const [errorFeedback, setErrorFeedback] = useState<ReactNode>(null);

  const { imagePolicyId = "" } = useParams();

  useSubscription<ImagePolicy_imagePolicyEvents_Subscription>(
    useMemo(
      () => ({
        subscription: IMAGE_POLICY_EVENTS_SUBSCRIPTION,
        variables: {},
        onNext: (response) => {
          if (response?.imagePolicy?.destroyed === imagePolicy.id) {
            navigate({ route: Route.imagePolicies });
          }
        },
      }),
      [imagePolicy.id, navigate],
    ),
  );

  useSubscription<ImagePolicy_imagePolicyCampaigns_Subscription>(
    useMemo(
      () => ({
        subscription: IMAGE_POLICY_CAMPAIGNS_SUBSCRIPTION,
        variables: {},
        onNext: (response) => {
          if (response?.imagePolicyCampaigns?.updated?.status === "FINISHED") {
            onRefresh();
          }
        },
      }),
      [onRefresh],
    ),
  );

  const [deleteImagePolicy, isDeletingImagePolicy] =
    useMutation<ImagePolicy_deleteImagePolicy_Mutation>(
      DELETE_IMAGE_POLICY_MUTATION,
    );

  const handleDeleteImagePolicy = useCallback(() => {
    deleteImagePolicy({
      variables: { imagePolicyId },
      onCompleted(_data, errors) {
        if (!errors || errors.length === 0 || errors[0].code === "not_found") {
          return navigate({ route: Route.imagePolicies });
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
            id="pages.ImagePolicy.deletionErrorFeedback"
            defaultMessage="Could not delete the Image Policy, please try again."
          />,
        );
        setShowDeleteModal(false);
      },
    });
  }, [deleteImagePolicy, imagePolicyId, navigate]);

  const [updateImagePolicy, isUpdatingImagePolicy] =
    useMutation<ImagePolicy_updateImagePolicy_Mutation>(
      UPDATE_IMAGE_POLICY_MUTATION,
    );

  const handleUpdateImagePolicy = useCallback(
    (data: ImagePolicyUpdateFormData, onSuccess?: () => void) => {
      const input =
        data.type === "SIGNED_BY" && data.publicKeyId
          ? { type: data.type, publicKeyId: data.publicKeyId }
          : { type: data.type };

      updateImagePolicy({
        variables: { imagePolicyId, input },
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
              id="pages.ImagePolicy.updateErrorFeedback"
              defaultMessage="Could not update the Image Policy, please try again."
            />,
          );
        },
      });
    },
    [updateImagePolicy, imagePolicyId],
  );

  return (
    <Page>
      <Page.Header title={imagePolicy.repository} />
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

          {imagePolicy.inDeletion && (
            <Alert variant="warning" className="mb-0">
              {imagePolicy.hasActiveCampaign ? (
                <FormattedMessage
                  id="pages.ImagePolicy.inDeletionActiveBanner"
                  defaultMessage="This image policy is currently being removed from devices by an unset campaign. It will be permanently deleted once the campaign finishes."
                />
              ) : (
                <FormattedMessage
                  id="pages.ImagePolicy.inDeletionRetryBanner"
                  defaultMessage="This image policy is marked for deletion, but no unset campaign is currently running. Check Security Campaigns or retry deletion below."
                />
              )}
            </Alert>
          )}

          {!imagePolicy.inDeletion && imagePolicy.hasActiveCampaign && (
            <Alert variant="info" className="mb-0">
              <FormattedMessage
                id="pages.ImagePolicy.activeCampaignBanner"
                defaultMessage="An active campaign is currently syncing this image policy to devices. Editing and deletion are disabled until it completes."
              />
            </Alert>
          )}

          <Card className="gap-2 border-0 shadow-sm flex-grow-1 p-4">
            <UpdateImagePolicyForm
              imagePolicyRef={imagePolicy}
              publicKeyOptions={publicKeyOptions}
              isLoading={isUpdatingImagePolicy}
              onSubmit={handleUpdateImagePolicy}
              onDelete={() => setShowDeleteModal(true)}
            />
          </Card>
        </Stack>

        {showDeleteModal && (
          <DeleteModal
            confirmText={imagePolicy.repository}
            onCancel={() => setShowDeleteModal(false)}
            onConfirm={handleDeleteImagePolicy}
            isDeleting={isDeletingImagePolicy}
            title={
              <FormattedMessage
                id="pages.ImagePolicy.deleteModal.title"
                defaultMessage="Delete Image Policy"
              />
            }
          >
            <p>
              <FormattedMessage
                id="pages.ImagePolicy.deleteModal.description"
                defaultMessage="This will mark <bold>{repository}</bold> for deletion and start a fleet-wide unset campaign to remove it from devices. Once the campaign finishes, the image policy will be permanently deleted."
                values={{
                  repository: imagePolicy.repository,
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

interface ImagePolicyWrapperProps {
  imagePolicyQuery: PreloadedQuery<ImagePolicy_imagePolicy_Query>;
  onRefresh: () => void;
}

const ImagePolicyWrapper = ({
  imagePolicyQuery,
  onRefresh,
}: ImagePolicyWrapperProps) => {
  const data = usePreloadedQuery<ImagePolicy_imagePolicy_Query>(
    IMAGE_POLICY_QUERY,
    imagePolicyQuery,
  );
  const publicKeyOptions = usePublicKeyOptions(data);

  if (!data.imagePolicy) {
    return (
      <Result.NotFound
        title={
          <FormattedMessage
            id="pages.ImagePolicy.imagePolicyNotFound.title"
            defaultMessage="Image Policy not found."
          />
        }
      >
        <Link route={Route.imagePolicies}>
          <FormattedMessage
            id="pages.ImagePolicy.imagePolicyNotFound.message"
            defaultMessage="Return to the Image Policies list."
          />
        </Link>
      </Result.NotFound>
    );
  }

  return (
    <ImagePolicyContent
      imagePolicy={data.imagePolicy}
      publicKeyOptions={publicKeyOptions}
      onRefresh={onRefresh}
    />
  );
};

const ImagePolicyPage = () => {
  const { imagePolicyId = "" } = useParams();

  const [imagePolicyQuery, getImagePolicy] =
    useQueryLoader<ImagePolicy_imagePolicy_Query>(IMAGE_POLICY_QUERY);

  const fetchImagePolicy = useCallback(() => {
    getImagePolicy({ imagePolicyId }, { fetchPolicy: "network-only" });
  }, [getImagePolicy, imagePolicyId]);

  useEffect(fetchImagePolicy, [fetchImagePolicy]);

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
        onReset={fetchImagePolicy}
      >
        {imagePolicyQuery && (
          <ImagePolicyWrapper
            imagePolicyQuery={imagePolicyQuery}
            onRefresh={fetchImagePolicy}
          />
        )}
      </ErrorBoundary>
    </Suspense>
  );
};

export default ImagePolicyPage;
