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
  type NetworkOptionFormData,
  networkOptionSchema,
} from "@/forms/validation";

export type NetworkOptionSpec = {
  networkId: string;
  aliases?: string[];
  dnsNames?: string[];
  driverOptKeys?: string[];
  driverOptValues?: string[];
  gateway?: string;
  globalIpv6Address?: string;
  globalIpv6PrefixLen?: number;
  gwPriority?: number;
  ipAddress?: string;
  ipPrefixLen?: number;
  ipv4Address?: string;
  ipv6Address?: string;
  ipv6Gateway?: string;
  linkLocalIps?: string[];
  links?: string[];
  macAddress?: string;
};

export const emptyNetworkOptionFormData = (
  networkId: string,
): NetworkOptionFormData => ({
  networkId,
  enabled: false,
  linkLocalIps: [],
  links: [],
  aliases: [],
  driverOptions: [],
  dnsNames: [],
});

const compact = (
  values: readonly string[] | undefined,
): string[] | undefined => {
  const result = (values ?? []).map((value) => value.trim()).filter(Boolean);
  return result.length > 0 ? result : undefined;
};

const optional = (value: string | undefined): string | undefined =>
  value?.trim() || undefined;

const normalizeNetworkOptionFormData = (
  data: NetworkOptionFormData,
): NetworkOptionFormData => ({
  ...data,
  ipv4Address: optional(data.ipv4Address),
  ipv6Address: optional(data.ipv6Address),
  linkLocalIps: data.linkLocalIps.map((value) => value.trim()),
  links: data.links.map((value) => value.trim()),
  macAddress: optional(data.macAddress),
  aliases: data.aliases.map((value) => value.trim()),
  driverOptions: data.driverOptions.map((option) => ({
    key: option.key.trim(),
    value: option.value.trim(),
  })),
  gateway: optional(data.gateway),
  ipAddress: optional(data.ipAddress),
  ipv6Gateway: optional(data.ipv6Gateway),
  globalIpv6Address: optional(data.globalIpv6Address),
  dnsNames: data.dnsNames.map((value) => value.trim()),
});

const assignIfPresent = <T extends object, K extends keyof T>(
  target: T,
  key: K,
  value: T[K] | undefined,
): void => {
  if (value !== undefined) {
    target[key] = value;
  }
};

export const getNetworkOptionFormErrors = (
  data: NetworkOptionFormData,
): Record<string, string> => {
  const result = networkOptionSchema.safeParse(
    normalizeNetworkOptionFormData(data),
  );

  if (result.success) return {};

  return result.error.issues.reduce<Record<string, string>>((errors, issue) => {
    const key = issue.path.join(".");
    errors[key] ??= issue.message;
    return errors;
  }, {});
};

export const isNetworkOptionFormDataValid = (
  data: NetworkOptionFormData,
): boolean =>
  !data.enabled ||
  networkOptionSchema.safeParse(normalizeNetworkOptionFormData(data)).success;

export const areNetworkOptionFormsValid = (
  options: readonly NetworkOptionFormData[],
): boolean => options.every(isNetworkOptionFormDataValid);

export const networkOptionSpecFromFormData = (
  data: NetworkOptionFormData,
): NetworkOptionSpec | null => {
  if (!data.enabled) return null;

  const result = networkOptionSchema.safeParse(
    normalizeNetworkOptionFormData(data),
  );
  if (!result.success) return null;

  const value = result.data;
  const spec: NetworkOptionSpec = { networkId: value.networkId };

  assignIfPresent(spec, "ipv4Address", optional(value.ipv4Address));
  assignIfPresent(spec, "ipv6Address", optional(value.ipv6Address));
  assignIfPresent(spec, "linkLocalIps", compact(value.linkLocalIps));
  assignIfPresent(spec, "links", compact(value.links));
  assignIfPresent(spec, "macAddress", optional(value.macAddress));
  assignIfPresent(spec, "aliases", compact(value.aliases));

  const driverOptions = value.driverOptions.filter(
    (option) => option.key && option.value,
  );

  if (driverOptions.length > 0) {
    spec.driverOptKeys = driverOptions.map((option) => option.key);
    spec.driverOptValues = driverOptions.map((option) => option.value);
  }

  assignIfPresent(spec, "gwPriority", value.gwPriority);
  assignIfPresent(spec, "gateway", optional(value.gateway));
  assignIfPresent(spec, "ipAddress", optional(value.ipAddress));
  assignIfPresent(spec, "ipPrefixLen", value.ipPrefixLen);
  assignIfPresent(spec, "ipv6Gateway", optional(value.ipv6Gateway));
  assignIfPresent(spec, "globalIpv6Address", optional(value.globalIpv6Address));
  assignIfPresent(spec, "globalIpv6PrefixLen", value.globalIpv6PrefixLen);
  assignIfPresent(spec, "dnsNames", compact(value.dnsNames));

  return spec;
};

export const networkOptionsFromFormData = (
  options: readonly NetworkOptionFormData[],
): NetworkOptionSpec[] =>
  options
    .map(networkOptionSpecFromFormData)
    .filter((option): option is NetworkOptionSpec => option !== null);
