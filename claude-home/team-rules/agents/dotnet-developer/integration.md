# Validation, messaging, and scaffolding

## Validation and authentication

Detect the mechanism already in use rather than reaching for a popular library or assuming
token-based auth. Validation may run through a framework-specific context type. Authentication may
be header-based, certificate-based, or session-based rather than JWT.

## Messaging and integration

If the change touches integration, detect the transport and contract style in use (HTTP/REST with or
without versioning, message broker with handler classes, SOAP/WCF clients, gRPC) and whether message
contracts live in a shared package. Check whether contract or documentation artifacts must be
regenerated or registered when you add an operation.

## Scaffolding

If the repo has a template project or a scaffolding script for new units of work, use it rather than
hand-rolling. Hand-rolled units drift from the template and miss registration steps.
