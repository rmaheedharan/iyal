# ADR-003: AI Provider Abstraction and Local Models

- Status: Proposed
- Date: 2026-12-05

## Context
The product supports bring-your-own-provider and should use Mac on-device models when available. It must not become dependent on one vendor.

## Proposed direction
Define a provider-neutral capability interface. Implement Apple Foundation Models as a macOS adapter where available, and cloud provider adapters behind the same task/tool contract. Evaluate MLX/Core ML for additional local model options.

## Requirements
- Runtime capability detection.
- Explicit provider/model selection and privacy policy.
- Credentials in Keychain.
- Tool calling and structured output where supported.
- Fallback behavior when local model is unavailable.
- Clear disclosure before remote document transmission.
- Model output validation before applying edits.

## Consequences
- Provider capabilities differ; do not pretend all models support identical tools or context sizes.
- Model routing must consider task requirements and privacy.
- Local inference has device, OS, language, and resource constraints.

## Validation
Prototype summarization, structured extraction, tool calling, and diagram-spec generation across available local and cloud providers. Measure latency, reliability, and resource usage.
