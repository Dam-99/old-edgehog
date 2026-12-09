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

import { useState } from "react";
import { ToggleButton, ToggleButtonGroup } from "react-bootstrap";
import { defineMessages, FormattedMessage, useIntl } from "react-intl";

import Button from "@/components/ui/button/Button";
import CollapseItem from "@/components/ui/collapse-item/CollapseItem";
import Form from "@/components/ui/form/Form";
import { FormRow } from "@/components/ui/form-row/FormRow";
import Icon from "@/components/ui/icon/Icon";
import Stack from "@/components/ui/stack/Stack";
import StringArrayFormInput from "@/components/apps/containers/string-array-form-input/StringArrayFormInput";
import FormFeedback from "@/forms/FormFeedback";
import type { NetworkOptionFormData } from "@/forms/validation";
import { getNetworkOptionFormErrors } from "@/lib/network-options";

const messages = defineMessages({
  netOptsModeNone: {
    id: "components.apps.containers.network-option-input.NetworkOptionInput.netOptsModeNone",
    defaultMessage: "No config",
  },
  netOptsModeOverride: {
    id: "components.apps.containers.network-option-input.NetworkOptionInput.netOptsModeOverride",
    defaultMessage: "Options override",
  },
  ipv4Address: {
    id: "components.apps.containers.network-option-input.NetworkOptionInput.ipv4Address",
    defaultMessage: "IPv4 address",
  },
  ipv6Address: {
    id: "components.apps.containers.network-option-input.NetworkOptionInput.ipv6Address",
    defaultMessage: "IPv6 address",
  },
  linkLocalIps: {
    id: "components.apps.containers.network-option-input.NetworkOptionInput.linkLocalIps",
    defaultMessage: "Link-local IPs",
  },
  links: {
    id: "components.apps.containers.network-option-input.NetworkOptionInput.links",
    defaultMessage: "Links",
  },
  macAddress: {
    id: "components.apps.containers.network-option-input.NetworkOptionInput.macAddress",
    defaultMessage: "MAC address",
  },
  aliases: {
    id: "components.apps.containers.network-option-input.NetworkOptionInput.aliases",
    defaultMessage: "Aliases",
  },
  driverOptions: {
    id: "components.apps.containers.network-option-input.NetworkOptionInput.driverOptions",
    defaultMessage: "Driver options",
  },
  addDriverOption: {
    id: "components.apps.containers.network-option-input.NetworkOptionInput.addDriverOption",
    defaultMessage: "Add driver option",
  },
  gwPriority: {
    id: "components.apps.containers.network-option-input.NetworkOptionInput.gwPriority",
    defaultMessage: "Gateway priority",
  },
  gateway: {
    id: "components.apps.containers.network-option-input.NetworkOptionInput.gateway",
    defaultMessage: "Gateway",
  },
  ipAddress: {
    id: "components.apps.containers.network-option-input.NetworkOptionInput.ipAddress",
    defaultMessage: "IP address",
  },
  ipPrefixLen: {
    id: "components.apps.containers.network-option-input.NetworkOptionInput.ipPrefixLen",
    defaultMessage: "IP prefix length",
  },
  ipv6Gateway: {
    id: "components.apps.containers.network-option-input.NetworkOptionInput.ipv6Gateway",
    defaultMessage: "IPv6 gateway",
  },
  globalIpv6Address: {
    id: "components.apps.containers.network-option-input.NetworkOptionInput.globalIpv6Address",
    defaultMessage: "Global IPv6 address",
  },
  globalIpv6PrefixLen: {
    id: "components.apps.containers.network-option-input.NetworkOptionInput.globalIpv6PrefixLen",
    defaultMessage: "Global IPv6 prefix length",
  },
  dnsNames: {
    id: "components.apps.containers.network-option-input.NetworkOptionInput.dnsNames",
    defaultMessage: "DNS names",
  },
  key: {
    id: "components.apps.containers.network-option-input.NetworkOptionInput.key",
    defaultMessage: "Key",
  },
  value: {
    id: "components.apps.containers.network-option-input.NetworkOptionInput.value",
    defaultMessage: "Value",
  },
});

type NetworkOptionMode = "none" | "override";

type NetworkOptionInputProps = {
  id: string;
  networkLabel: string | null;
  value: NetworkOptionFormData;
  onChange: (value: NetworkOptionFormData) => void;
};

const NetworkOptionInput = ({
  id,
  networkLabel,
  value,
  onChange,
}: NetworkOptionInputProps) => {
  const intl = useIntl();
  const [open, setOpen] = useState(true);
  const errors = getNetworkOptionFormErrors(value);

  const update = <K extends keyof NetworkOptionFormData>(
    field: K,
    fieldValue: NetworkOptionFormData[K],
  ) => onChange({ ...value, [field]: fieldValue });

  const updateDriverOption = (
    index: number,
    field: "key" | "value",
    fieldValue: string,
  ) =>
    update(
      "driverOptions",
      value.driverOptions.map((option, i) =>
        i === index ? { ...option, [field]: fieldValue } : option,
      ),
    );

  const getArrayErrors = (field: string, length: number) =>
    Array.from({ length }, (_, index) => {
      const message = errors[`${field}.${index}`];
      return message ? { message } : {};
    });

  const modeToggle = (
    <ToggleButtonGroup
      type="radio"
      name={`${id}-mode`}
      value={value.enabled ? "override" : "none"}
      onChange={(mode: NetworkOptionMode) => {
        const enabled = mode === "override";
        if (enabled) {
          setOpen(true);
        }
        update("enabled", enabled);
      }}
      size="sm"
    >
      <ToggleButton
        id={`${id}-mode-none`}
        value="none"
        variant="outline-primary"
      >
        <FormattedMessage {...messages.netOptsModeNone} />
      </ToggleButton>

      <ToggleButton
        id={`${id}-mode-override`}
        value="override"
        variant="outline-primary"
      >
        <FormattedMessage {...messages.netOptsModeOverride} />
      </ToggleButton>
    </ToggleButtonGroup>
  );

  return (
    <div
      className="border rounded p-3 bg-light"
      data-testid={`network-option-${value.networkId}`}
    >
      {value.enabled ? (
        <CollapseItem
          title={networkLabel || value.networkId}
          open={open}
          onToggle={() => setOpen((prev) => !prev)}
          caretPosition="right"
          bottomContent={modeToggle}
          headerClassName="btn-sm fw-bold mb-2 text-secondary p-0 border-0 bg-transparent shadow-none"
          contentClassName="pt-2"
        >
          <Stack gap={2}>
            <FormRow
              id={`${id}-ipv4Address`}
              label={<FormattedMessage {...messages.ipv4Address} />}
            >
              <Form.Control
                value={value.ipv4Address ?? ""}
                isInvalid={!!errors.ipv4Address}
                onChange={(event) =>
                  update("ipv4Address", event.target.value || undefined)
                }
              />
              <FormFeedback feedback={errors.ipv4Address} />
            </FormRow>

            <FormRow
              id={`${id}-ipv6Address`}
              label={<FormattedMessage {...messages.ipv6Address} />}
            >
              <Form.Control
                value={value.ipv6Address ?? ""}
                isInvalid={!!errors.ipv6Address}
                onChange={(event) =>
                  update("ipv6Address", event.target.value || undefined)
                }
              />
              <FormFeedback feedback={errors.ipv6Address} />
            </FormRow>

            <FormRow
              id={`${id}-linkLocalIps`}
              label={<FormattedMessage {...messages.linkLocalIps} />}
            >
              <StringArrayFormInput
                value={value.linkLocalIps}
                errors={getArrayErrors(
                  "linkLocalIps",
                  value.linkLocalIps.length,
                )}
                onChange={(values) => update("linkLocalIps", values)}
              />
            </FormRow>

            <FormRow
              id={`${id}-links`}
              label={<FormattedMessage {...messages.links} />}
            >
              <StringArrayFormInput
                value={value.links}
                onChange={(values) => update("links", values)}
              />
            </FormRow>

            <FormRow
              id={`${id}-macAddress`}
              label={<FormattedMessage {...messages.macAddress} />}
            >
              <Form.Control
                value={value.macAddress ?? ""}
                isInvalid={!!errors.macAddress}
                onChange={(event) =>
                  update("macAddress", event.target.value || undefined)
                }
              />
              <FormFeedback feedback={errors.macAddress} />
            </FormRow>

            <FormRow
              id={`${id}-aliases`}
              label={<FormattedMessage {...messages.aliases} />}
            >
              <StringArrayFormInput
                value={value.aliases}
                errors={getArrayErrors("aliases", value.aliases.length)}
                onChange={(values) => update("aliases", values)}
              />
            </FormRow>

            <FormRow
              id={`${id}-driverOptions`}
              label={<FormattedMessage {...messages.driverOptions} />}
            >
              <div className="p-3 border rounded">
                <Stack gap={2}>
                  {value.driverOptions.map((option, index) => (
                    <Stack direction="horizontal" gap={2} key={index}>
                      <Form.Control
                        aria-label={intl.formatMessage(messages.key)}
                        placeholder={intl.formatMessage(messages.key)}
                        value={option.key}
                        onChange={(event) =>
                          updateDriverOption(index, "key", event.target.value)
                        }
                      />
                      <Form.Control
                        aria-label={intl.formatMessage(messages.value)}
                        placeholder={intl.formatMessage(messages.value)}
                        value={option.value}
                        onChange={(event) =>
                          updateDriverOption(index, "value", event.target.value)
                        }
                      />
                      <Button
                        variant="shadow-danger"
                        onClick={() =>
                          update(
                            "driverOptions",
                            value.driverOptions.filter((_, i) => i !== index),
                          )
                        }
                      >
                        <Icon className="text-danger" icon="delete" />
                      </Button>
                    </Stack>
                  ))}
                  <Button
                    className="me-auto"
                    variant="outline-primary"
                    onClick={() =>
                      update("driverOptions", [
                        ...value.driverOptions,
                        { key: "", value: "" },
                      ])
                    }
                  >
                    <FormattedMessage {...messages.addDriverOption} />
                  </Button>
                  <FormFeedback feedback={errors.driverOptions} />
                </Stack>
              </div>
            </FormRow>

            <FormRow
              id={`${id}-gwPriority`}
              label={<FormattedMessage {...messages.gwPriority} />}
            >
              <Form.Control
                type="number"
                value={value.gwPriority ?? ""}
                isInvalid={!!errors.gwPriority}
                onChange={(event) =>
                  update(
                    "gwPriority",
                    event.target.value === ""
                      ? undefined
                      : Number(event.target.value),
                  )
                }
              />
              <FormFeedback feedback={errors.gwPriority} />
            </FormRow>

            <FormRow
              id={`${id}-gateway`}
              label={<FormattedMessage {...messages.gateway} />}
            >
              <Form.Control
                value={value.gateway ?? ""}
                isInvalid={!!errors.gateway}
                onChange={(event) =>
                  update("gateway", event.target.value || undefined)
                }
              />
              <FormFeedback feedback={errors.gateway} />
            </FormRow>

            <FormRow
              id={`${id}-ipAddress`}
              label={<FormattedMessage {...messages.ipAddress} />}
            >
              <Form.Control
                value={value.ipAddress ?? ""}
                isInvalid={!!errors.ipAddress}
                onChange={(event) =>
                  update("ipAddress", event.target.value || undefined)
                }
              />
              <FormFeedback feedback={errors.ipAddress} />
            </FormRow>

            <FormRow
              id={`${id}-ipPrefixLen`}
              label={<FormattedMessage {...messages.ipPrefixLen} />}
            >
              <Form.Control
                type="number"
                value={value.ipPrefixLen ?? ""}
                isInvalid={!!errors.ipPrefixLen}
                onChange={(event) =>
                  update(
                    "ipPrefixLen",
                    event.target.value === ""
                      ? undefined
                      : Number(event.target.value),
                  )
                }
              />
              <FormFeedback feedback={errors.ipPrefixLen} />
            </FormRow>

            <FormRow
              id={`${id}-ipv6Gateway`}
              label={<FormattedMessage {...messages.ipv6Gateway} />}
            >
              <Form.Control
                value={value.ipv6Gateway ?? ""}
                isInvalid={!!errors.ipv6Gateway}
                onChange={(event) =>
                  update("ipv6Gateway", event.target.value || undefined)
                }
              />
              <FormFeedback feedback={errors.ipv6Gateway} />
            </FormRow>

            <FormRow
              id={`${id}-globalIpv6Address`}
              label={<FormattedMessage {...messages.globalIpv6Address} />}
            >
              <Form.Control
                value={value.globalIpv6Address ?? ""}
                isInvalid={!!errors.globalIpv6Address}
                onChange={(event) =>
                  update("globalIpv6Address", event.target.value || undefined)
                }
              />
              <FormFeedback feedback={errors.globalIpv6Address} />
            </FormRow>

            <FormRow
              id={`${id}-globalIpv6PrefixLen`}
              label={<FormattedMessage {...messages.globalIpv6PrefixLen} />}
            >
              <Form.Control
                type="number"
                value={value.globalIpv6PrefixLen ?? ""}
                isInvalid={!!errors.globalIpv6PrefixLen}
                onChange={(event) =>
                  update(
                    "globalIpv6PrefixLen",
                    event.target.value === ""
                      ? undefined
                      : Number(event.target.value),
                  )
                }
              />
              <FormFeedback feedback={errors.globalIpv6PrefixLen} />
            </FormRow>

            <FormRow
              id={`${id}-dnsNames`}
              label={<FormattedMessage {...messages.dnsNames} />}
            >
              <StringArrayFormInput
                value={value.dnsNames}
                errors={getArrayErrors("dnsNames", value.dnsNames.length)}
                onChange={(values) => update("dnsNames", values)}
              />
            </FormRow>
          </Stack>
        </CollapseItem>
      ) : (
        <>
          <div className="fw-bold mb-2 small text-secondary">
            {networkLabel || value.networkId}
          </div>
          {modeToggle}
        </>
      )}
    </div>
  );
};

export default NetworkOptionInput;
