package tn.supcom.basilcare;

import jakarta.ws.rs.ApplicationPath;
import jakarta.ws.rs.core.Application;

/**
 * WildFly serves this WAR at the root of its own host (iam.&lt;domain&gt;, deploy/wildfly/add-api.cli),
 * so the endpoints are https://iam.&lt;domain&gt;/authorize, /oauth/token, /jwk, ...
 */
@ApplicationPath("/")
public class IamApplication extends Application {
}