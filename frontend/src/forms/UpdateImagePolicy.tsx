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
import { useMemo, useState } from "react";
import { useForm, useWatch } from "react-hook-form";
import { FormattedMessage, useIntl } from "react-intl";
import { graphql, useFragment } from "react-relay/hooks";

import type { UpdateImagePolicy_imagePolicy_Fragment$key } from "@/api/__generated__/UpdateImagePolicy_imagePolicy_Fragment.graphql";

import ResourceSyncBadge from "@/components/security/resource-sync-badge/ResourceSyncBadge";
import Button from "@/components/ui/button/Button";
import { FormRow } from "@/components/ui/form-row/FormRow";
import FormValue from "@/components/ui/form-value/FormValue";
import Spinner from "@/components/ui/spinner/Spinner";
import Stack from "@/components/ui/stack/Stack";
import FormFeedback from "@/forms/FormFeedback";
import SelectFormField from "@/forms/SelectFormFIeld";
import {
  type ImagePolicyUpdateFormData,
  imagePolicyUpdateSchema,
} from "@/forms/validation";
import type { Option } from "@/hooks/options";

const IMAGE_POLICY_FRAGMENT = graphql`
  fragment UpdateImagePolicy_imagePolicy_Fragment on ImagePolicy {
    id
    repository
    registryId
    type
    inDeletion
    hasActiveCampaign
    publicKey {
      id
      fingerprint
    }
  }
`;

interface Props {
  imagePolicyRef: UpdateImagePolicy_imagePolicy_Fragment$key;
  publicKeyOptions: readonly Option[];
  isLoading?: boolean;
  onSubmit: (data: ImagePolicyUpdateFormData, onSuccess?: () => void) => void;
  onDelete: () => void;
}

const UpdateImagePolicyForm = ({
  imagePolicyRef,
  publicKeyOptions,
  isLoading = false,
  onSubmit,
  onDelete,
}: Props) => {
  const intl = useIntl();
  const {
    repository,
    registryId,
    type,
    inDeletion,
    hasActiveCampaign,
    publicKey,
  } = useFragment(IMAGE_POLICY_FRAGMENT, imagePolicyRef);

  const defaultValues = useMemo<ImagePolicyUpdateFormData>(
    () => ({
      type,
      publicKeyId: publicKey?.id ?? null,
    }),
    [type, publicKey?.id],
  );

  const {
    control,
    reset,
    handleSubmit,
    setValue,
    formState: { errors, isDirty },
  } = useForm<ImagePolicyUpdateFormData>({
    mode: "onTouched",
    defaultValues,
    resolver: zodResolver(imagePolicyUpdateSchema),
  });

  const [prevDefaultValues, setPrevDefaultValues] = useState(defaultValues);
  if (prevDefaultValues !== defaultValues) {
    reset(defaultValues);
    setPrevDefaultValues(defaultValues);
  }

  const selectedType = useWatch({ control, name: "type" });

  const mergedPublicKeyOptions = useMemo<Option[]>(() => {
    if (
      publicKey &&
      !publicKeyOptions.some((opt) => opt.value === publicKey.id)
    ) {
      return [
        { value: publicKey.id, label: publicKey.fingerprint },
        ...publicKeyOptions,
      ];
    }
    return [...publicKeyOptions];
  }, [publicKey, publicKeyOptions]);

  const typeOptions: Option[] = [
    {
      value: "REJECT",
      label: intl.formatMessage({
        id: "forms.UpdateImagePolicy.typeReject",
        defaultMessage: "Reject",
      }),
    },
    {
      value: "SIGNED_BY",
      label: intl.formatMessage({
        id: "forms.UpdateImagePolicy.typeSignedBy",
        defaultMessage: "Signed by",
      }),
    },
  ];

  const handleFormSubmit = (data: ImagePolicyUpdateFormData) => {
    onSubmit(data, () => {
      reset(data);
    });
  };

  const isEditLocked = inDeletion || hasActiveCampaign;
  const canSubmit = !isLoading && !isEditLocked && isDirty;
  const canReset = !isLoading && !isEditLocked && isDirty;
  const canDelete = !isLoading && !hasActiveCampaign;

  return (
    <form onSubmit={handleSubmit(handleFormSubmit)} autoComplete="off">
      <Stack gap={3}>
        <FormRow
          id="image-policy-form-status"
          label={
            <FormattedMessage
              id="forms.UpdateImagePolicy.statusLabel"
              defaultMessage="Status"
            />
          }
        >
          <FormValue>
            <ResourceSyncBadge
              inDeletion={inDeletion}
              hasActiveCampaign={hasActiveCampaign}
            />
          </FormValue>
        </FormRow>

        <FormRow
          id="image-policy-form-repository"
          label={
            <FormattedMessage
              id="forms.UpdateImagePolicy.repositoryLabel"
              defaultMessage="Repository Scope"
            />
          }
        >
          <FormValue>{repository}</FormValue>
        </FormRow>

        <FormRow
          id="image-policy-form-registry-id"
          label={
            <FormattedMessage
              id="forms.UpdateImagePolicy.registryIdLabel"
              defaultMessage="Registry ID"
            />
          }
        >
          <FormValue>
            <code className="text-break">{registryId}</code>
          </FormValue>
        </FormRow>

        <FormRow
          id="image-policy-form-type"
          label={
            <FormattedMessage
              id="forms.UpdateImagePolicy.typeLabel"
              defaultMessage="Policy Type"
            />
          }
        >
          <SelectFormField
            control={control}
            name="type"
            inputId="image-policy-form-type"
            options={typeOptions}
            isDisabled={isEditLocked || isLoading}
            onChange={(option) => {
              if (option?.value === "REJECT") {
                setValue("publicKeyId", null, {
                  shouldDirty: true,
                  shouldValidate: true,
                });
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
                id="forms.UpdateImagePolicy.publicKeyLabel"
                defaultMessage="Public Key"
              />
            }
          >
            <SelectFormField
              control={control}
              name="publicKeyId"
              inputId="image-policy-form-public-key"
              options={mergedPublicKeyOptions}
              isClearable
              isDisabled={isEditLocked || isLoading}
              placeholder={intl.formatMessage({
                id: "forms.UpdateImagePolicy.publicKeyPlaceholder",
                defaultMessage: "Select a public key...",
              })}
            />
            {errors.publicKeyId?.message && (
              <div className="invalid-feedback d-block">
                <FormFeedback feedback={errors.publicKeyId.message} />
              </div>
            )}
          </FormRow>
        )}

        <Stack
          direction="horizontal"
          gap={3}
          className="justify-content-end align-items-center"
        >
          <Button variant="primary" type="submit" disabled={!canSubmit}>
            {isLoading && <Spinner size="sm" className="me-2" />}
            <FormattedMessage
              id="forms.UpdateImagePolicy.submitButton"
              defaultMessage="Update"
            />
          </Button>
          <Button
            variant="secondary"
            type="button"
            disabled={!canReset}
            onClick={() => reset()}
          >
            <FormattedMessage
              id="forms.UpdateImagePolicy.resetButton"
              defaultMessage="Reset"
            />
          </Button>
          <Button
            variant="danger"
            type="button"
            disabled={!canDelete}
            onClick={onDelete}
          >
            {inDeletion ? (
              <FormattedMessage
                id="forms.UpdateImagePolicy.retryDeleteButton"
                defaultMessage="Retry Deletion"
              />
            ) : (
              <FormattedMessage
                id="forms.UpdateImagePolicy.deleteButton"
                defaultMessage="Delete"
              />
            )}
          </Button>
        </Stack>
      </Stack>
    </form>
  );
};

export default UpdateImagePolicyForm;
