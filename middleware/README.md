# Middleware

- [core](core/README.md): reserved for shared server code; no implementation yet.
- [api](api/README.md): REST API, data ingestion and application business rules.
- [iam](iam/README.md): accounts, authentication and access tokens.

From the repository root:

```bash
mvn --file middleware/iam/pom.xml verify
mvn --file middleware/api/pom.xml verify
```

The output files are `middleware/iam/target/iam-1.0.war` and
`middleware/api/target/api-1.0.war` (the course's `add-api.cli` serves `<name>-<version>.war`).
WildFly serves each one at the root of its own host: `https://iam.<domain>` and
`https://api.<domain>` (resources under `/api`). CORS is answered by WildFly, not by the WARs.
