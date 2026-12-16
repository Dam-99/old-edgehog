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
import { type ChangeEvent, useRef } from "react";
import { useForm } from "react-hook-form";
import { FormattedMessage } from "react-intl";

import Button from "@/components/ui/button/Button";
import Form from "@/components/ui/form/Form";
import { FormRow } from "@/components/ui/form-row/FormRow";
import Spinner from "@/components/ui/spinner/Spinner";
import Stack from "@/components/ui/stack/Stack";
import FormFeedback from "@/forms/FormFeedback";
import {
  type PublicKeyCreateFormData,
  publicKeyCreateSchema,
} from "@/forms/validation";

const initialData: PublicKeyCreateFormData = {
  label: "",
  pem: "",
};

interface Props {
  isLoading?: boolean;
  onSubmit: (data: PublicKeyCreateFormData) => void;
}

const CreatePublicKey = ({ isLoading = false, onSubmit }: Props) => {
  const fileInputRef = useRef<HTMLInputElement>(null);

  const {
    register,
    handleSubmit,
    setValue,
    formState: { errors },
  } = useForm<PublicKeyCreateFormData>({
    mode: "onTouched",
    defaultValues: initialData,
    resolver: zodResolver(publicKeyCreateSchema),
  });

  const handleFileChange = (event: ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    if (!file) return;

    const reader = new FileReader();
    reader.onload = () => {
      if (typeof reader.result === "string") {
        setValue("pem", reader.result.trim(), {
          shouldValidate: true,
          shouldDirty: true,
        });
      }
    };
    reader.readAsText(file);
    event.target.value = "";
  };

  return (
    <form onSubmit={handleSubmit(onSubmit)} autoComplete="off">
      <Stack gap={3}>
        <FormRow
          id="public-key-form-label"
          label={
            <FormattedMessage
              id="forms.CreatePublicKey.labelLabel"
              defaultMessage="Label"
            />
          }
        >
          <Form.Control
            {...register("label")}
            placeholder="e.g. Production Signing Key"
            isInvalid={!!errors.label}
          />
          <FormFeedback feedback={errors.label?.message} />
        </FormRow>

        <FormRow
          id="public-key-form-pem"
          label={
            <FormattedMessage
              id="forms.CreatePublicKey.pemLabel"
              defaultMessage="X.509 Certificate (PEM)"
            />
          }
        >
          <Stack gap={2}>
            <div className="d-flex align-items-center gap-2">
              <input
                ref={fileInputRef}
                type="file"
                accept=".pem,.crt,.cer"
                className="d-none"
                onChange={handleFileChange}
                aria-label="Load certificate file"
              />
              <Button
                type="button"
                variant="outline-secondary"
                size="sm"
                onClick={() => fileInputRef.current?.click()}
                disabled={isLoading}
              >
                <FormattedMessage
                  id="forms.CreatePublicKey.loadFileButton"
                  defaultMessage="Load from .pem / .crt file"
                />
              </Button>
            </div>
            <Form.Control
              as="textarea"
              rows={8}
              className="font-monospace"
              {...register("pem")}
              placeholder={
                "-----BEGIN CERTIFICATE-----\n...\n-----END CERTIFICATE-----"
              }
              isInvalid={!!errors.pem}
            />
            <FormFeedback feedback={errors.pem?.message} />
          </Stack>
        </FormRow>

        <div className="d-flex justify-content-end align-items-center">
          <Button variant="primary" type="submit" disabled={isLoading}>
            {isLoading && <Spinner size="sm" className="me-2" />}
            <FormattedMessage
              id="forms.CreatePublicKey.submitButton"
              defaultMessage="Create"
            />
          </Button>
        </div>
      </Stack>
    </form>
  );
};

export default CreatePublicKey;
