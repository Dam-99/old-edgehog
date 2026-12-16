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

import { type ReactNode, useCallback, useState } from "react";
import { Card } from "react-bootstrap";
import { FormattedMessage } from "react-intl";
import { graphql, useMutation } from "react-relay/hooks";

import type { PublicKeyCreate_createPublicKey_Mutation } from "@/api/__generated__/PublicKeyCreate_createPublicKey_Mutation.graphql";

import Alert from "@/components/ui/alert/Alert";
import Page from "@/components/ui/page/Page";
import CreatePublicKeyForm from "@/forms/CreatePublicKey";
import type { PublicKeyCreateFormData } from "@/forms/validation";
import { Route, useNavigate } from "@/Navigation";

const CREATE_PUBLIC_KEY_MUTATION = graphql`
  mutation PublicKeyCreate_createPublicKey_Mutation(
    $input: CreatePublicKeyInput!
  ) {
    createPublicKey(input: $input) {
      result {
        id
      }
    }
  }
`;

const PublicKeyCreatePage = () => {
  const [errorFeedback, setErrorFeedback] = useState<ReactNode>(null);
  const navigate = useNavigate();

  const [createPublicKey, isCreatingPublicKey] =
    useMutation<PublicKeyCreate_createPublicKey_Mutation>(
      CREATE_PUBLIC_KEY_MUTATION,
    );

  const handleCreatePublicKey = useCallback(
    (data: PublicKeyCreateFormData) => {
      createPublicKey({
        variables: {
          input: {
            label: data.label.trim() || undefined,
            pem: data.pem.trim(),
          },
        },
        onCompleted(response, errors) {
          const publicKeyId = response.createPublicKey?.result?.id;
          if (publicKeyId) {
            return navigate({ route: Route.publicKeys });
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
              id="pages.PublicKeyCreate.creationErrorFeedback"
              defaultMessage="Could not create the Public Key, please try again."
            />,
          );
        },
      });
    },
    [createPublicKey, navigate],
  );

  return (
    <Page>
      <Page.Header
        title={
          <FormattedMessage
            id="pages.PublicKeyCreate.title"
            defaultMessage="Create Public Key"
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
          <CreatePublicKeyForm
            onSubmit={handleCreatePublicKey}
            isLoading={isCreatingPublicKey}
          />
        </Card>
      </Page.Main>
    </Page>
  );
};

export default PublicKeyCreatePage;
