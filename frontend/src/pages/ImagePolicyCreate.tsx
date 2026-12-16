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
} from "react-relay";

import type { ImagePolicyCreate_createImagePolicy_Mutation } from "@/api/__generated__/ImagePolicyCreate_createImagePolicy_Mutation.graphql";
import type { ImagePolicyCreate_getOptions_Query } from "@/api/__generated__/ImagePolicyCreate_getOptions_Query.graphql";

import Alert from "@/components/ui/alert/Alert";
import Center from "@/components/ui/center/Center";
import Page from "@/components/ui/page/Page";
import Spinner from "@/components/ui/spinner/Spinner";
import CreateImagePolicyForm from "@/forms/CreateImagePolicy";
import type { ImagePolicyCreateFormData } from "@/forms/validation";
import { usePublicKeyOptions } from "@/hooks/options";
import { Route, useNavigate } from "@/Navigation";

const GET_OPTIONS_QUERY = graphql`
  query ImagePolicyCreate_getOptions_Query {
    ...hooks_PublicKeysOptionsFragment
  }
`;

const CREATE_IMAGE_POLICY_MUTATION = graphql`
  mutation ImagePolicyCreate_createImagePolicy_Mutation(
    $input: CreateImagePolicyInput!
  ) {
    createImagePolicy(input: $input) {
      result {
        id
      }
    }
  }
`;

interface ImagePolicyCreateContentProps {
  optionsQuery: PreloadedQuery<ImagePolicyCreate_getOptions_Query>;
}

const ImagePolicyCreateContent = ({
  optionsQuery,
}: ImagePolicyCreateContentProps) => {
  const [errorFeedback, setErrorFeedback] = useState<ReactNode>(null);
  const navigate = useNavigate();

  const optionsData = usePreloadedQuery<ImagePolicyCreate_getOptions_Query>(
    GET_OPTIONS_QUERY,
    optionsQuery,
  );
  const publicKeyOptions = usePublicKeyOptions(optionsData);

  const [createImagePolicy, isCreatingImagePolicy] =
    useMutation<ImagePolicyCreate_createImagePolicy_Mutation>(
      CREATE_IMAGE_POLICY_MUTATION,
    );

  const handleCreateImagePolicy = useCallback(
    (data: ImagePolicyCreateFormData) => {
      const input =
        data.type === "SIGNED_BY" && data.publicKeyId
          ? {
              repository: data.repository.trim(),
              type: data.type,
              publicKeyId: data.publicKeyId,
            }
          : {
              repository: data.repository.trim(),
              type: data.type,
            };

      createImagePolicy({
        variables: { input },
        onCompleted(response, errors) {
          const imagePolicyId = response.createImagePolicy?.result?.id;
          if (imagePolicyId) {
            return navigate({ route: Route.imagePolicies });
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
              id="pages.ImagePolicyCreate.creationErrorFeedback"
              defaultMessage="Could not create the Image Policy, please try again."
            />,
          );
        },
      });
    },
    [createImagePolicy, navigate],
  );

  return (
    <Page>
      <Page.Header
        title={
          <FormattedMessage
            id="pages.ImagePolicyCreate.title"
            defaultMessage="Create Image Policy"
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
          <CreateImagePolicyForm
            publicKeyOptions={publicKeyOptions}
            onSubmit={handleCreateImagePolicy}
            isLoading={isCreatingImagePolicy}
          />
        </Card>
      </Page.Main>
    </Page>
  );
};

const ImagePolicyCreatePage = () => {
  const [optionsQuery, getOptions] =
    useQueryLoader<ImagePolicyCreate_getOptions_Query>(GET_OPTIONS_QUERY);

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
          <ImagePolicyCreateContent optionsQuery={optionsQuery} />
        )}
      </ErrorBoundary>
    </Suspense>
  );
};

export default ImagePolicyCreatePage;
