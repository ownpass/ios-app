import AuthenticationServices
import SwiftUI

/// Opened by iOS over another app or a browser, to pick a login for its form. It runs apart from the app.
final class CredentialProviderViewController: ASCredentialProviderViewController {
    override func prepareCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
        // iOS gives a web address, or for an app the domain that app says is its own.
        let urls = serviceIdentifiers.map(\.identifier)
        show(FillView(
            urls: urls,
            fill: { [weak self] username, password in
                self?.extensionContext.completeRequest(
                    withSelectedCredential: ASPasswordCredential(user: username, password: password)
                )
            },
            cancel: { [weak self] in
                self?.extensionContext.cancelRequest(withError: NSError(
                    domain: ASExtensionErrorDomain, code: ASExtensionError.userCanceled.rawValue
                ))
            }
        ))
    }

    /// A sign in with a passkey. iOS has checked that the app or website may ask for this relying party.
    override func prepareCredentialList(
        for serviceIdentifiers: [ASCredentialServiceIdentifier], requestParameters: ASPasskeyCredentialRequestParameters
    ) {
        let rpId = requestParameters.relyingPartyIdentifier
        show(PasskeyListView(
            rpId: rpId,
            allowed: requestParameters.allowedCredentials,
            use: { [weak self] passkey in
                let signed = try passkey.sign(clientDataHash: requestParameters.clientDataHash)
                self?.extensionContext.completeAssertionRequest(using: ASPasskeyAssertionCredential(
                    userHandle: signed.userHandle,
                    relyingParty: rpId,
                    signature: signed.signature,
                    clientDataHash: requestParameters.clientDataHash,
                    authenticatorData: signed.authenticatorData,
                    credentialID: signed.credentialId
                ))
            },
            cancel: { [weak self] in self?.cancel() }
        ))
    }

    /// A new passkey would have to reach the server first, and this extension has no session.
    override func prepareInterface(forPasskeyRegistration registrationRequest: any ASCredentialRequest) {
        show(NoPasskeyRegistrationView { [weak self] in self?.cancel() })
    }

    private func cancel() {
        extensionContext.cancelRequest(withError: NSError(
            domain: ASExtensionErrorDomain, code: ASExtensionError.userCanceled.rawValue
        ))
    }

    override func prepareInterfaceForExtensionConfiguration() {
        show(ConfiguredView { [weak self] in self?.extensionContext.completeExtensionConfigurationRequest() })
    }

    private func show(_ view: some View) {
        let host = UIHostingController(rootView: view.preferredColorScheme(.light).tint(.greenDark))
        addChild(host)
        host.view.frame = self.view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.view.addSubview(host.view)
        host.didMove(toParent: self)
    }
}
