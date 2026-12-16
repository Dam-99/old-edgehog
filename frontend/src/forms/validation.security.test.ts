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

import { describe, expect, it } from "vitest";

import {
  imagePolicyCreateSchema,
  imagePolicyUpdateSchema,
  isValidImagePolicyRepository,
  isValidPublicKeyPem,
  publicKeyCreateSchema,
  publicKeyUpdateSchema,
  securityCampaignCreateSchema,
} from "@/forms/validation";

describe("Security validation schemas", () => {
  describe("isValidImagePolicyRepository", () => {
    it.each([
      "docker.io",
      "docker.io/library",
      "quay.io/my-org",
      "registry.example.com:5000/team/app_v1.2",
      "192.168.1.10:5000/org/repo",
      "[::1]:5000/team/app",
      "localhost",
    ])("accepts valid repository scope %s", (repo) => {
      expect(isValidImagePolicyRepository(repo)).toBe(true);
    });

    it.each([
      "",
      "https://docker.io/library",
      "docker.io/library:latest",
      "docker.io/library@sha256:abcdef",
      "docker.io/library/",
      "docker.io/UpperCase",
      "docker.io/*",
      "registry.example.com:99999/app",
      "999.999.999.999/app",
    ])("rejects invalid repository scope %s", (repo) => {
      expect(isValidImagePolicyRepository(repo)).toBe(false);
    });
  });

  describe("isValidPublicKeyPem", () => {
    it("accepts PEM certificate framing with base64 body", () => {
      const pem =
        "-----BEGIN CERTIFICATE-----\nMIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8A\n-----END CERTIFICATE-----";
      expect(isValidPublicKeyPem(pem)).toBe(true);
    });

    it("rejects empty, non-PEM, or empty-body strings", () => {
      expect(isValidPublicKeyPem("")).toBe(false);
      expect(isValidPublicKeyPem("not a pem")).toBe(false);
      expect(
        isValidPublicKeyPem(
          "-----BEGIN CERTIFICATE-----\n-----END CERTIFICATE-----",
        ),
      ).toBe(false);
    });
  });

  describe("publicKeyCreateSchema & publicKeyUpdateSchema", () => {
    it("allows optional label and validates PEM", () => {
      const valid = publicKeyCreateSchema.safeParse({
        label: "Prod Signing Key",
        pem: "-----BEGIN CERTIFICATE-----\nMIIBIjAN\n-----END CERTIFICATE-----",
      });
      expect(valid.success).toBe(true);

      const withoutLabel = publicKeyCreateSchema.safeParse({
        label: "   ",
        pem: "-----BEGIN CERTIFICATE-----\nMIIBIjAN\n-----END CERTIFICATE-----",
      });
      expect(withoutLabel.success).toBe(true);
      if (withoutLabel.success) {
        expect(withoutLabel.data.label).toBe("");
      }

      const invalid = publicKeyCreateSchema.safeParse({
        label: "",
        pem: "invalid",
      });
      expect(invalid.success).toBe(false);

      expect(publicKeyUpdateSchema.safeParse({ label: "" }).success).toBe(true);
      expect(publicKeyUpdateSchema.safeParse({ label: "  " }).success).toBe(
        true,
      );
    });
  });

  describe("imagePolicyCreateSchema & imagePolicyUpdateSchema", () => {
    it("allows REJECT without publicKeyId", () => {
      expect(
        imagePolicyCreateSchema.safeParse({
          repository: "docker.io/library",
          type: "REJECT",
          publicKeyId: null,
        }).success,
      ).toBe(true);
    });

    it("requires publicKeyId for SIGNED_BY", () => {
      const missing = imagePolicyCreateSchema.safeParse({
        repository: "quay.io/my-org",
        type: "SIGNED_BY",
        publicKeyId: null,
      });
      expect(missing.success).toBe(false);

      const present = imagePolicyCreateSchema.safeParse({
        repository: "quay.io/my-org",
        type: "SIGNED_BY",
        publicKeyId: "pk-123",
      });
      expect(present.success).toBe(true);

      expect(
        imagePolicyUpdateSchema.safeParse({
          type: "SIGNED_BY",
          publicKeyId: "",
        }).success,
      ).toBe(false);
    });
  });

  describe("securityCampaignCreateSchema", () => {
    it("accepts fleet-wide (null channelId) public key and image policy campaigns", () => {
      expect(
        securityCampaignCreateSchema.safeParse({
          name: "Fleet Key Rollout",
          operationType: "PUBLIC_KEY_ADD",
          publicKeyId: "pk-1",
          channelId: null,
          maxFailurePercentage: 100,
          maxInProgressOperations: 100,
          requestRetries: 3,
          requestTimeoutSeconds: 300,
        }).success,
      ).toBe(true);

      expect(
        securityCampaignCreateSchema.safeParse({
          name: "Missing Policy",
          operationType: "IMAGE_POLICY_UPDATE",
          imagePolicyId: null,
          channelId: null,
          maxFailurePercentage: 10,
          maxInProgressOperations: 5,
          requestRetries: 3,
          requestTimeoutSeconds: 30,
        }).success,
      ).toBe(false);
    });
  });
});
