// Where the API and the IAM are. WildFly serves each part of BasilCare on its own host
// (deploy/wildfly): farmer.<domain> and admin.<domain> for the two PWAs, api.<domain> and
// iam.<domain> for the two WARs. <domain> is this page's host name without its first label,
// so the same files work on a laptop (basilcare.test) and on the production domain.
const { protocol, hostname, port } = window.location;
const domain = hostname.replace(/^[^.]+\./, "");
const sibling = (name) => `${protocol}//${name}.${domain}${port ? `:${port}` : ""}`;

export const API = `${sibling("api")}/api`;
export const IAM = sibling("iam");
