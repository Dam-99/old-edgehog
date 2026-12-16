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
  type SecurityCampaignCreateFormData,
  securityCampaignCreateSchema,
} from "@/forms/validation";
import type { Option } from "@/hooks/options";

const initialData: SecurityCampaignCreateFormData = {
  name: "",
  operationType: "PUBLIC_KEY_ADD",
  publicKeyId: null,
  imagePolicyId: null,
  channelId: null,
  maxFailurePercentage: 100,
  maxInProgressOperations: 100,
  requestRetries: 3,
  requestTimeoutSeconds: 300,
  scheduledAtTimestamp: null,
};

interface Props {
  publicKeyAddOptions: readonly Option[];
  publicKeyUnsetOptions: readonly Option[];
  imagePolicyOptions: readonly Option[];
  channelOptions: readonly Option[];
  isLoading?: boolean;
  onSubmit: (data: SecurityCampaignCreateFormData) => void;
}

const CreateSecurityCampaign = ({
  publicKeyAddOptions,
  publicKeyUnsetOptions,
  imagePolicyOptions,
  channelOptions,
  isLoading = false,
  onSubmit,
}: Props) => {
  const intl = useIntl();

  const {
    register,
    control,
    handleSubmit,
    getValues,
    setValue,
    formState: { errors },
  } = useForm<SecurityCampaignCreateFormData>({
    mode: "onTouched",
    defaultValues: initialData,
    resolver: zodResolver(securityCampaignCreateSchema) as never,
  });

  const operationType = useWatch({ control, name: "operationType" });
  const isPublicKeyOp =
    operationType === "PUBLIC_KEY_ADD" || operationType === "PUBLIC_KEY_UNSET";
  const publicKeyOptions =
    operationType === "PUBLIC_KEY_ADD"
      ? publicKeyAddOptions
      : publicKeyUnsetOptions;

  const operationOptions: Option[] = [
    {
      value: "PUBLIC_KEY_ADD",
      label: intl.formatMessage({
        id: "forms.CreateSecurityCampaign.opPublicKeyAdd",
        defaultMessage: "Public Key — Add",
      }),
    },
    {
      value: "PUBLIC_KEY_UNSET",
      label: intl.formatMessage({
        id: "forms.CreateSecurityCampaign.opPublicKeyUnset",
        defaultMessage: "Public Key — Unset",
      }),
    },
    {
      value: "IMAGE_POLICY_ADD",
      label: intl.formatMessage({
        id: "forms.CreateSecurityCampaign.opImagePolicyAdd",
        defaultMessage: "Image Policy — Add",
      }),
    },
    {
      value: "IMAGE_POLICY_UPDATE",
      label: intl.formatMessage({
        id: "forms.CreateSecurityCampaign.opImagePolicyUpdate",
        defaultMessage: "Image Policy — Update",
      }),
    },
    {
      value: "IMAGE_POLICY_UNSET",
      label: intl.formatMessage({
        id: "forms.CreateSecurityCampaign.opImagePolicyUnset",
        defaultMessage: "Image Policy — Unset",
      }),
    },
  ];

  return (
    <form onSubmit={handleSubmit(onSubmit)} autoComplete="off">
      <Stack gap={3}>
        <FormRow
          id="security-campaign-name"
          label={
            <FormattedMessage
              id="forms.CreateSecurityCampaign.nameLabel"
              defaultMessage="Campaign Name"
            />
          }
        >
          <Form.Control
            {...register("name")}
            placeholder="e.g. Roll out signing key"
            isInvalid={!!errors.name}
          />
          <FormFeedback feedback={errors.name?.message} />
        </FormRow>

        <FormRow
          id="security-campaign-operation"
          label={
            <FormattedMessage
              id="forms.CreateSecurityCampaign.operationTypeLabel"
              defaultMessage="Operation"
            />
          }
        >
          <SelectFormField
            control={control}
            name="operationType"
            inputId="security-campaign-operation"
            options={operationOptions}
            isDisabled={isLoading}
            onChange={(option) => {
              const nextOp = option?.value;
              const nextIsPk =
                nextOp === "PUBLIC_KEY_ADD" || nextOp === "PUBLIC_KEY_UNSET";
              if (nextIsPk) {
                setValue("imagePolicyId", null);
                const currentPkId = getValues("publicKeyId");
                if (
                  nextOp === "PUBLIC_KEY_ADD" &&
                  currentPkId &&
                  !publicKeyAddOptions.some((o) => o.value === currentPkId)
                ) {
                  setValue("publicKeyId", null);
                }
              } else {
                setValue("publicKeyId", null);
              }
            }}
          />
          <FormFeedback feedback={errors.operationType?.message} />
        </FormRow>

        {isPublicKeyOp ? (
          <FormRow
            id="security-campaign-public-key"
            label={
              <FormattedMessage
                id="forms.CreateSecurityCampaign.publicKeyLabel"
                defaultMessage="Public Key"
              />
            }
          >
            <SelectFormField
              control={control}
              name="publicKeyId"
              inputId="security-campaign-public-key"
              options={publicKeyOptions}
              isClearable
              isDisabled={isLoading}
              placeholder={intl.formatMessage({
                id: "forms.CreateSecurityCampaign.publicKeyPlaceholder",
                defaultMessage: "Select a public key...",
              })}
            />
            {errors.publicKeyId?.message && (
              <div className="invalid-feedback d-block">
                <FormFeedback feedback={errors.publicKeyId.message} />
              </div>
            )}
          </FormRow>
        ) : (
          <FormRow
            id="security-campaign-image-policy"
            label={
              <FormattedMessage
                id="forms.CreateSecurityCampaign.imagePolicyLabel"
                defaultMessage="Image Policy"
              />
            }
          >
            <SelectFormField
              control={control}
              name="imagePolicyId"
              inputId="security-campaign-image-policy"
              options={imagePolicyOptions}
              isClearable
              isDisabled={isLoading}
              placeholder={intl.formatMessage({
                id: "forms.CreateSecurityCampaign.imagePolicyPlaceholder",
                defaultMessage: "Select an image policy...",
              })}
            />
            {errors.imagePolicyId?.message && (
              <div className="invalid-feedback d-block">
                <FormFeedback feedback={errors.imagePolicyId.message} />
              </div>
            )}
          </FormRow>
        )}

        <FormRow
          id="security-campaign-channel"
          label={
            <FormattedMessage
              id="forms.CreateSecurityCampaign.channelLabel"
              defaultMessage="Channel (Optional)"
            />
          }
        >
          <SelectFormField
            control={control}
            name="channelId"
            inputId="security-campaign-channel"
            options={channelOptions}
            isClearable
            isDisabled={isLoading}
            placeholder={intl.formatMessage({
              id: "forms.CreateSecurityCampaign.channelPlaceholder",
              defaultMessage: "Leave empty to target all devices (Fleet-wide)",
            })}
          />
        </FormRow>

        <FormRow
          id="security-campaign-max-in-progress"
          label={
            <FormattedMessage
              id="forms.CreateSecurityCampaign.maxInProgressOperationsLabel"
              defaultMessage="Max Pending Operations"
            />
          }
        >
          <Form.Control
            type="number"
            min={1}
            {...register("maxInProgressOperations")}
            isInvalid={!!errors.maxInProgressOperations}
          />
          <FormFeedback feedback={errors.maxInProgressOperations?.message} />
        </FormRow>

        <FormRow
          id="security-campaign-max-failure"
          label={
            <FormattedMessage
              id="forms.CreateSecurityCampaign.maxFailurePercentageLabel"
              defaultMessage="Max Failures (%)"
            />
          }
        >
          <Form.Control
            type="number"
            min={0}
            max={100}
            step="any"
            {...register("maxFailurePercentage")}
            isInvalid={!!errors.maxFailurePercentage}
          />
          <FormFeedback feedback={errors.maxFailurePercentage?.message} />
        </FormRow>

        <FormRow
          id="security-campaign-retries"
          label={
            <FormattedMessage
              id="forms.CreateSecurityCampaign.requestRetriesLabel"
              defaultMessage="Request Retries"
            />
          }
        >
          <Form.Control
            type="number"
            min={0}
            {...register("requestRetries")}
            isInvalid={!!errors.requestRetries}
          />
          <FormFeedback feedback={errors.requestRetries?.message} />
        </FormRow>

        <FormRow
          id="security-campaign-timeout"
          label={
            <FormattedMessage
              id="forms.CreateSecurityCampaign.requestTimeoutSecondsLabel"
              defaultMessage="Request Timeout (seconds)"
            />
          }
        >
          <Form.Control
            type="number"
            min={30}
            {...register("requestTimeoutSeconds")}
            isInvalid={!!errors.requestTimeoutSeconds}
          />
          <FormFeedback feedback={errors.requestTimeoutSeconds?.message} />
        </FormRow>

        <div className="d-flex justify-content-end align-items-center">
          <Button variant="primary" type="submit" disabled={isLoading}>
            {isLoading && <Spinner size="sm" className="me-2" />}
            <FormattedMessage
              id="forms.CreateSecurityCampaign.submitButton"
              defaultMessage="Create"
            />
          </Button>
        </div>
      </Stack>
    </form>
  );
};

export default CreateSecurityCampaign;
