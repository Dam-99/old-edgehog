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

import { zodResolver } from "@hookform/resolvers/zod";
import { useForm, useWatch } from "react-hook-form";
import { FormattedMessage, useIntl } from "react-intl";

import Button from "@/components/ui/button/Button";
import Form from "@/components/ui/form/Form";
import { FormRow } from "@/components/ui/form-row/FormRow";
import Spinner from "@/components/ui/spinner/Spinner";
import Stack from "@/components/ui/stack/Stack";
import FormFeedback from "@/forms/FormFeedback";
import SelectFormField from "@/forms/SelectFormFIeld";
import {
  type ImagePolicyCreateFormData,
  imagePolicyCreateSchema,
} from "@/forms/validation";
import type { Option } from "@/hooks/options";
import { Link, Route } from "@/Navigation";

const initialData: ImagePolicyCreateFormData = {
  repository: "",
  type: "REJECT",
  publicKeyId: null,
};

interface Props {
  publicKeyOptions: readonly Option[];
  isLoading?: boolean;
  onSubmit: (data: ImagePolicyCreateFormData) => void;
}

const CreateImagePolicy = ({
  publicKeyOptions,
  isLoading = false,
  onSubmit,
}: Props) => {
  const intl = useIntl();

  const {
    register,
    control,
    handleSubmit,
    setValue,
    formState: { errors },
  } = useForm<ImagePolicyCreateFormData>({
    mode: "onTouched",
    defaultValues: initialData,
    resolver: zodResolver(imagePolicyCreateSchema),
  });

  const selectedType = useWatch({ control, name: "type" });

  const typeOptions: Option[] = [
    {
      value: "REJECT",
      label: intl.formatMessage({
        id: "forms.CreateImagePolicy.typeReject",
        defaultMessage: "Reject",
      }),
    },
    {
      value: "SIGNED_BY",
      label: intl.formatMessage({
        id: "forms.CreateImagePolicy.typeSignedBy",
        defaultMessage: "Signed by",
      }),
    },
  ];

  return (
    <form onSubmit={handleSubmit(onSubmit)} autoComplete="off">
      <Stack gap={3}>
        <FormRow
          id="image-policy-form-repository"
          label={
            <FormattedMessage
              id="forms.CreateImagePolicy.repositoryLabel"
              defaultMessage="Repository Scope"
            />
          }
        >
          <Form.Control
            {...register("repository")}
            placeholder="e.g. docker.io/library or registry.example.com:5000/team/app"
            isInvalid={!!errors.repository}
          />
          <FormFeedback feedback={errors.repository?.message} />
        </FormRow>

        <FormRow
          id="image-policy-form-type"
          label={
            <FormattedMessage
              id="forms.CreateImagePolicy.typeLabel"
              defaultMessage="Policy Type"
            />
          }
        >
          <SelectFormField
            control={control}
            name="type"
            inputId="image-policy-form-type"
            options={typeOptions}
            isDisabled={isLoading}
            onChange={(option) => {
              if (option?.value === "REJECT") {
                setValue("publicKeyId", null, { shouldValidate: true });
              }
            }}
          />
          <FormFeedback feedback={errors.type?.message} />
        </FormRow>

        {selectedType === "SIGNED_BY" && (
          <FormRow
            id="image-policy-form-public-key"
            label={
              <FormattedMessage
                id="forms.CreateImagePolicy.publicKeyLabel"
                defaultMessage="Public Key"
              />
            }
          >
            <SelectFormField
              control={control}
              name="publicKeyId"
              inputId="image-policy-form-public-key"
              options={publicKeyOptions}
              isClearable
              isDisabled={isLoading}
              placeholder={intl.formatMessage({
                id: "forms.CreateImagePolicy.publicKeyPlaceholder",
                defaultMessage: "Select a public key...",
              })}
            />
            {errors.publicKeyId?.message && (
              <div className="invalid-feedback d-block">
                <FormFeedback feedback={errors.publicKeyId.message} />
              </div>
            )}
            {publicKeyOptions.length === 0 && (
              <div className="form-text">
                <FormattedMessage
                  id="forms.CreateImagePolicy.noPublicKeysHint"
                  defaultMessage="No active public keys available. <link>Create a Public Key</link> first."
                  values={{
                    link: (chunks) => (
                      <Link route={Route.publicKeysNew}>{chunks}</Link>
                    ),
                  }}
                />
              </div>
            )}
          </FormRow>
        )}

        <div className="d-flex justify-content-end align-items-center">
          <Button variant="primary" type="submit" disabled={isLoading}>
            {isLoading && <Spinner size="sm" className="me-2" />}
            <FormattedMessage
              id="forms.CreateImagePolicy.submitButton"
              defaultMessage="Create"
            />
          </Button>
        </div>
      </Stack>
    </form>
  );
};

export default CreateImagePolicy;
