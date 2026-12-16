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
  useState,
} from "react";
import { Card } from "react-bootstrap";
import { ErrorBoundary } from "react-error-boundary";
import { FormattedMessage } from "react-intl";
import {
  graphql,
  type PreloadedQuery,
  useMutation,
  usePreloadedQuery,
  useQueryLoader,
} from "react-relay/hooks";

import type {
  CampaignMechanismInput,
  SecurityCampaignCreate_createCampaign_Mutation,
} from "@/api/__generated__/SecurityCampaignCreate_createCampaign_Mutation.graphql";
import type { SecurityCampaignCreate_getOptions_Query } from "@/api/__generated__/SecurityCampaignCreate_getOptions_Query.graphql";

import Alert from "@/components/ui/alert/Alert";
import Center from "@/components/ui/center/Center";
import Page from "@/components/ui/page/Page";
import Spinner from "@/components/ui/spinner/Spinner";
import CreateSecurityCampaignForm from "@/forms/CreateSecurityCampaign";
import type { SecurityCampaignCreateFormData } from "@/forms/validation";
import {
  useChannelOptions,
  useImagePolicyOptions,
  usePublicKeyOptions,
} from "@/hooks/options";
import { Route, useNavigate } from "@/Navigation";

const GET_OPTIONS_QUERY = graphql`
  query SecurityCampaignCreate_getOptions_Query {
    ...hooks_PublicKeysOptionsFragment
    ...hooks_ImagePoliciesOptionsFragment
    ...hooks_ChannelsOptionsFragment
  }
`;

const CREATE_CAMPAIGN_MUTATION = graphql`
  mutation SecurityCampaignCreate_createCampaign_Mutation(
    $input: CreateCampaignInput!
  ) {
    createCampaign(input: $input) {
      result {
        id
      }
    }
  }
`;

const buildMechanismInput = (
  data: SecurityCampaignCreateFormData,
): CampaignMechanismInput => {
  const common = {
    maxFailurePercentage: data.maxFailurePercentage,
    maxInProgressOperations: data.maxInProgressOperations,
    requestRetries: data.requestRetries,
    requestTimeoutSeconds: data.requestTimeoutSeconds,
  };

  switch (data.operationType) {
    case "PUBLIC_KEY_ADD":
      return {
        publicKeyAdd: { ...common, publicKeyId: data.publicKeyId ?? undefined },
      };
    case "PUBLIC_KEY_UNSET":
      return {
        publicKeyUnset: {
          ...common,
          publicKeyId: data.publicKeyId ?? undefined,
        },
      };
    case "IMAGE_POLICY_ADD":
      return {
        imagePolicyAdd: {
          ...common,
          imagePolicyId: data.imagePolicyId ?? undefined,
        },
      };
    case "IMAGE_POLICY_UPDATE":
      return {
        imagePolicyUpdate: {
          ...common,
          imagePolicyId: data.imagePolicyId ?? undefined,
        },
      };
    case "IMAGE_POLICY_UNSET":
      return {
        imagePolicyUnset: {
          ...common,
          imagePolicyId: data.imagePolicyId ?? undefined,
        },
      };
  }
};

interface SecurityCampaignCreateContentProps {
  optionsQuery: PreloadedQuery<SecurityCampaignCreate_getOptions_Query>;
}

const SecurityCampaignCreateContent = ({
  optionsQuery,
}: SecurityCampaignCreateContentProps) => {
  const [errorFeedback, setErrorFeedback] = useState<ReactNode>(null);
  const navigate = useNavigate();

  const optionsData =
    usePreloadedQuery<SecurityCampaignCreate_getOptions_Query>(
      GET_OPTIONS_QUERY,
      optionsQuery,
    );
  const publicKeyAddOptions = usePublicKeyOptions(optionsData, {
    onlyWithPem: true,
  });
  const publicKeyUnsetOptions = usePublicKeyOptions(optionsData);
  const imagePolicyOptions = useImagePolicyOptions(optionsData);
  const channelOptions = useChannelOptions(optionsData);

  const [createCampaign, isCreatingCampaign] =
    useMutation<SecurityCampaignCreate_createCampaign_Mutation>(
      CREATE_CAMPAIGN_MUTATION,
    );

  const handleCreateCampaign = useCallback(
    (data: SecurityCampaignCreateFormData) => {
      const input = {
        name: data.name.trim(),
        campaignMechanism: buildMechanismInput(data),
        ...(data.channelId ? { channelId: data.channelId } : {}),
        ...(data.scheduledAtTimestamp
          ? { scheduledAtTimestamp: data.scheduledAtTimestamp.toISOString() }
          : {}),
      };

      createCampaign({
        variables: { input },
        onCompleted(response, errors) {
          const campaignId = response.createCampaign?.result?.id;
          if (campaignId) {
            return navigate({
              route: Route.securityCampaignsEdit,
              params: { securityCampaignId: campaignId },
            });
          }

          if (errors) {
            const feedback = errors
              .map(({ fields, message }) =>
                fields.length ? `${fields.join(" ")} ${message}` : message,
              )
              .join(". \n");
            return setErrorFeedback(feedback);
          }
        },
        onError() {
          setErrorFeedback(
            <FormattedMessage
              id="pages.SecurityCampaignCreate.creationErrorFeedback"
              defaultMessage="Could not create the Security Campaign, please try again."
            />,
          );
        },
      });
    },
    [createCampaign, navigate],
  );

  return (
    <Page>
      <Page.Header
        title={
          <FormattedMessage
            id="pages.SecurityCampaignCreate.title"
            defaultMessage="Create Security Campaign"
          />
        }
      />
      <Page.Main>
        <Alert
          show={!!errorFeedback}
          variant="danger"
          onClose={() => setErrorFeedback(null)}
          dismissible
        >
          {errorFeedback}
        </Alert>
        <Card className="gap-2 border-0 shadow-sm flex-grow-1 p-4">
          <CreateSecurityCampaignForm
            publicKeyAddOptions={publicKeyAddOptions}
            publicKeyUnsetOptions={publicKeyUnsetOptions}
            imagePolicyOptions={imagePolicyOptions}
            channelOptions={channelOptions}
            isLoading={isCreatingCampaign}
            onSubmit={handleCreateCampaign}
          />
        </Card>
      </Page.Main>
    </Page>
  );
};

const SecurityCampaignCreatePage = () => {
  const [optionsQuery, getOptions] =
    useQueryLoader<SecurityCampaignCreate_getOptions_Query>(GET_OPTIONS_QUERY);

  const fetchOptions = useCallback(() => {
    getOptions({}, { fetchPolicy: "store-and-network" });
  }, [getOptions]);

  useEffect(fetchOptions, [fetchOptions]);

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
        onReset={fetchOptions}
      >
        {optionsQuery && (
          <SecurityCampaignCreateContent optionsQuery={optionsQuery} />
        )}
      </ErrorBoundary>
    </Suspense>
  );
};

export default SecurityCampaignCreatePage;
