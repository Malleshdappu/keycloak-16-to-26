package info.mosip.keycloak.provider;

import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import java.util.logging.Logger;

import jakarta.ws.rs.core.MultivaluedMap;

import org.keycloak.Config;
import org.keycloak.authentication.FormAction;
import org.keycloak.authentication.FormActionFactory;
import org.keycloak.authentication.FormContext;
import org.keycloak.authentication.ValidationContext;
import org.keycloak.forms.login.LoginFormsProvider;
import org.keycloak.models.AuthenticationExecutionModel;
import org.keycloak.models.KeycloakSession;
import org.keycloak.models.KeycloakSessionFactory;
import org.keycloak.models.RealmModel;
import org.keycloak.models.RoleModel;
import org.keycloak.models.UserModel;
import org.keycloak.models.utils.FormMessage;
import org.keycloak.provider.ProviderConfigProperty;

public class CustomRegistrationProfile
        implements FormAction, FormActionFactory {

    public static final String PROVIDER_ID =
            "mosip-partner-role-assignment";

    private static final Logger LOG =
            Logger.getLogger(
                CustomRegistrationProfile.class.getName()
            );

    private static final String PARTNER_TYPE =
            "user.attributes.partnerType";

    private static final Set<String> ALLOWED_ROLES = Set.of(
            "AUTH_PARTNER",
            "CREDENTIAL_PARTNER",
            "DEVICE_PROVIDER",
            "FTM_PROVIDER"
    );

    private boolean isPmpClient(FormContext context) {

        String clientId = System.getenv("MOSIP_PMP_CLIENT_ID");

        return clientId != null
                && !clientId.isBlank()
                && "mosip".equals(context.getRealm().getName())
                && clientId.equals(
                    context.getAuthenticationSession()
                           .getClient().getClientId()
                );
    }

    private void validateRequired(
            MultivaluedMap<String, String> form,
            List<FormMessage> errors,
            String field,
            String message) {

        String value = form.getFirst(field);

        if (value == null || value.isBlank()) {
            errors.add(new FormMessage(field, message));
        }
    }

    @Override
    public void validate(ValidationContext context) {

        if (!isPmpClient(context)) {
            context.success();
            return;
        }

        MultivaluedMap<String, String> form =
                context.getHttpRequest()
                       .getDecodedFormParameters();

        List<FormMessage> errors = new ArrayList<>();

        validateRequired(
                form, errors,
                PARTNER_TYPE,
                "Please specify partner type"
        );

        validateRequired(
                form, errors,
                "user.attributes.organizationName",
                "Please specify organization name"
        );

        validateRequired(
                form, errors,
                "user.attributes.phoneNumber",
                "Please specify phone number"
        );

        validateRequired(
                form, errors,
                "user.attributes.address",
                "Please specify address"
        );

        String partnerType = form.getFirst(PARTNER_TYPE);

        if (partnerType == null
                || !ALLOWED_ROLES.contains(partnerType)
                || context.getRealm().getRole(partnerType) == null) {

            errors.add(
                new FormMessage(
                    PARTNER_TYPE,
                    "Invalid partner type"
                )
            );
        }

        if (!errors.isEmpty()) {
            context.error("invalid_registration");
            context.validationError(form, errors);
            return;
        }

        context.success();
    }

    @Override
    public void success(FormContext context) {

        if (!isPmpClient(context)) {
            return;
        }

        UserModel user = context.getUser();

        String partnerType =
                context.getHttpRequest()
                       .getDecodedFormParameters()
                       .getFirst(PARTNER_TYPE);

        if (user == null
                || partnerType == null
                || !ALLOWED_ROLES.contains(partnerType)) {

            throw new IllegalStateException(
                "Invalid MOSIP partner registration"
            );
        }

        RoleModel role =
                context.getRealm().getRole(partnerType);

        if (role == null) {
            throw new IllegalStateException(
                "MOSIP partner role does not exist"
            );
        }

        user.grantRole(role);

        LOG.info(
            "MOSIP partner role assigned: userId="
            + user.getId()
            + " role="
            + partnerType
        );
    }

    @Override
    public String getId() {
        return PROVIDER_ID;
    }

    @Override
    public String getDisplayType() {
        return "MOSIP Partner Role Assignment";
    }

    @Override
    public String getHelpText() {
        return "Validates MOSIP partner registration "
                + "and assigns permitted roles.";
    }

    @Override
    public String getReferenceCategory() {
        return null;
    }

    @Override
    public boolean isConfigurable() {
        return false;
    }

    @Override
    public boolean isUserSetupAllowed() {
        return false;
    }

    @Override
    public AuthenticationExecutionModel.Requirement[]
            getRequirementChoices() {

        return new AuthenticationExecutionModel.Requirement[] {
            AuthenticationExecutionModel.Requirement.REQUIRED,
            AuthenticationExecutionModel.Requirement.DISABLED
        };
    }

    @Override
    public List<ProviderConfigProperty> getConfigProperties() {
        return List.of();
    }

    @Override
    public FormAction create(KeycloakSession session) {
        return new CustomRegistrationProfile();
    }

    @Override
    public void buildPage(
            FormContext context,
            LoginFormsProvider form) {
    }

    @Override
    public boolean requiresUser() {
        return false;
    }

    @Override
    public boolean configuredFor(
            KeycloakSession session,
            RealmModel realm,
            UserModel user) {

        return true;
    }

    @Override
    public void setRequiredActions(
            KeycloakSession session,
            RealmModel realm,
            UserModel user) {
    }

    @Override
    public void init(Config.Scope config) {
    }

    @Override
    public void postInit(KeycloakSessionFactory factory) {
    }

    @Override
    public void close() {
    }
}
