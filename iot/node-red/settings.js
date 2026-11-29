/**
 * Node-RED settings for BasilCare. Only what differs from the defaults is here.
 * All options: https://nodered.org/docs/user-guide/runtime/settings-file
 *
 * Secrets never go in this file: they come from environment variables
 * (deploy/compose.yaml on a laptop, /etc/basilcare/node-red.env on the server).
 *
 * On the server Node-RED runs headless (NODE_RED_HEADLESS=true, set by deploy/linux/node-red.service):
 * no editor and no HTTP port at all, so WildFly stays the only web server reachable from outside.
 * It is then only an MQTT client and an HTTPS client of the API. On a laptop the editor listens on
 * port 1880, which deploy/compose.yaml publishes on 127.0.0.1 only.
 */
const headless = process.env.NODE_RED_HEADLESS === "true";

module.exports = {
    // No HTTP server at all when both are false (Node-RED logs "headless mode").
    httpAdminRoot: headless ? false : "/",
    httpNodeRoot: headless ? false : "/",

    // This folder is mounted as /data, so "Deploy" in the editor writes the
    // repository's iot/node-red/flows.json directly.
    flowFile: "flows.json",

    // Indented JSON, so "git diff" shows exactly which node changed.
    flowFilePretty: true,

    // Key that encrypts flows_cred.json (broker or API passwords).
    // Not set in development: Node-RED then generates one in .config.runtime.json.
    credentialSecret: process.env.NODE_RED_CREDENTIAL_SECRET || undefined,   // "" counts as not set

    // Editor login. Without it, anyone who reaches port 1880 can change the flows
    // and run code: port 1880 is never published beyond 127.0.0.1.
    // Make the hash with: docker compose exec nodered node-red admin hash-pw
    adminAuth: process.env.NODE_RED_ADMIN_HASH ? {
        type: "credentials",
        users: [{ username: "admin", password: process.env.NODE_RED_ADMIN_HASH, permissions: "*" }],
    } : undefined,

    uiPort: 1880,

    logging: {
        console: { level: "info", metrics: false, audit: false },
    },

    editorTheme: {
        projects: { enabled: false },   // Git is handled outside Node-RED
    },
};
