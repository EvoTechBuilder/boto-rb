---
title: Endpoints
parent: Guide
lang: en
permalink: /guide/endpoints/
nav_order: 1
---

# Endpoints

An endpoint is a class that inherits from `Boto::Endpoint` and declares its route, its typed params and its return schema. The logic lives in `call`.

## Verbs

The verbs are `get`, `post`, `put`, `patch`, `delete` and `query`.
