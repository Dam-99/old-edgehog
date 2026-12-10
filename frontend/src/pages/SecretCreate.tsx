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

import { ReactNode, useCallback, useState } from "react";
import { FormattedMessage } from "react-intl";
import { graphql, useMutation } from "react-relay/hooks";
import { Card } from "react-bootstrap";

import type { SecretCreate_SecretCreate_Mutation } from "@/api/__generated__/SecretCreate_SecretCreate_Mutation.graphql";

import Alert from "@/components/ui/alert/Alert";
import Page from "@/components/ui/page/Page";
import { Route, useNavigate } from "@/Navigation";
import CreateSecretForm from "@/forms/CreateSecret";
import { SecretFormData } from "@/forms/validation";

const CREATE__SECRET_MUTATION = graphql`
  mutation SecretCreate_SecretCreate_Mutation($input: CreateSecretInput!) {
    createSecret(input: $input) {
      result {
        id
      }
    }
  }
`;

const SecretCreatePage = () => {
  const [errorFeedback, setErrorFeedback] = useState<ReactNode>(null);
  const navigate = useNavigate();

  const [createSecret, isCreatingSecret] =
    useMutation<SecretCreate_SecretCreate_Mutation>(CREATE__SECRET_MUTATION);

  const handleCreateSecret = useCallback(
    (Secret: SecretFormData) => {
      createSecret({
        variables: { input: Secret },
        onCompleted(data, errors) {
          const SecretId = data.createSecret?.result?.id;
          if (SecretId) {
            return navigate({
              route: Route.secrets,
            });
          }
          if (errors) {
            const errorFeedback = errors
              .map(({ fields, message }) =>
                fields.length ? `${fields.join(" ")} ${message}` : message,
              )
              .join(". \n");
            return setErrorFeedback(errorFeedback);
          }
        },
        onError() {
          setErrorFeedback(
            <FormattedMessage
              id="pages.SecretCreate.creationErrorFeedback"
              defaultMessage="Could not create the  Secret, please try again."
            />,
          );
        },
      });
    },
    [createSecret, navigate],
  );

  return (
    <Page>
      <Page.Header
        title={
          <FormattedMessage
            id="pages.SecretCreate.title"
            defaultMessage="Create  Secret"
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
        <Card className="gap-2 border-0 shadow-sm flex-grow-1 p-4 ">
          <CreateSecretForm
            onSubmit={handleCreateSecret}
            isLoading={isCreatingSecret}
          />
        </Card>
      </Page.Main>
    </Page>
  );
};

export default SecretCreatePage;
