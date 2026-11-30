package tn.supcom.basilcare;

import jakarta.ws.rs.ApplicationPath;
import jakarta.ws.rs.core.Application;

/**
 * Turns on Jakarta REST for this WAR. WildFly serves the WAR at the root of its own host
 * (api.&lt;domain&gt;, deploy/wildfly/add-api.cli), and the resources are under /api:
 * https://api.&lt;domain&gt;/api/health, /api/me, ...
 */
@ApplicationPath("api")
public class ApiApplication extends Application {
}