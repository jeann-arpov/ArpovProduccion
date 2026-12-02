public class SGL_RedirectController {
  public String jwtToken { get; set; }
  public String targetUrl { get; set; }
  public String licenseCode { get; set; }

  public String userId { get; set; }
  public String contactId { get; set; }
  public String licenseId { get; set; }
  public String returnUrl { get; set; }

  public SGL_RedirectController() {
    // obtener los parámetros desde la URL
    userId = ApexPages.currentPage().getParameters().get('userId');
    contactId = ApexPages.currentPage().getParameters().get('contactId');
    licenseId = ApexPages.currentPage().getParameters().get('licenseId');
    returnUrl = ApexPages.currentPage().getParameters().get('returnUrl');
    targetUrl = getUrl();
  }

  @AuraEnabled(cacheable=true)
  public static String getUrl() {
    // Community users cannot query Organization; detect sandbox from My Domain.
    System.Domain domain = System.DomainParser.parse(
      System.Url.getOrgDomainUrl().getHost()
    );
    String entorno = String.isNotBlank(domain.getSandboxName())
      ? 'Sandbox'
      : 'Prod';

    Parametro_Portal_Licencias__mdt licParam = Parametro_Portal_Licencias__mdt.getInstance(
      entorno
    );

    return licParam.url__c;
  }

  public PageReference init() {
    String uid = userId;
    String cid = contactId;
    if (String.isBlank(uid) || String.isBlank(cid)) {
      User runningUser = [
        SELECT Id, ContactId
        FROM User
        WHERE Id = :UserInfo.getUserId()
        LIMIT 1
      ];
      if (String.isBlank(uid)) {
        uid = runningUser.Id;
      }
      if (String.isBlank(cid)) {
        cid = runningUser.ContactId;
      }
    }
    jwtToken = singleLicenseJWTSigner(uid, cid, licenseId);
    if (String.isBlank(jwtToken) || String.isBlank(targetUrl)) {
      return null;
    }

    if (String.isNotBlank(licenseId)) {
      List<Licencia__c> licenses = [
        SELECT Name
        FROM Licencia__c
        WHERE Id = :licenseId
        LIMIT 1
      ];
      if (!licenses.isEmpty()) {
        licenseCode = licenses[0].Name;
      }
    }

    // 302 antes de pintar la comunidad. La pestaña nueva no muestra el portal.
    String dest =
      targetUrl +
      (String.isNotBlank(licenseCode)
        ? '/License/' + EncodingUtil.urlEncode(licenseCode, 'UTF-8')
        : '') +
      '?token=' +
      EncodingUtil.urlEncode(jwtToken, 'UTF-8');
    if (isSameHost(returnUrl)) {
      dest += '&url=' + EncodingUtil.urlEncode(returnUrl, 'UTF-8');
    }
    PageReference redirect = new PageReference(dest);
    redirect.setRedirect(true);
    return redirect;
  }

  private Boolean isSameHost(String candidate) {
    if (String.isBlank(candidate)) {
      return false;
    }
    try {
      String candidateHost = new URL(candidate).getHost();
      String requestHost = URL.getCurrentRequestUrl().getHost();
      return String.isNotBlank(candidateHost) &&
        candidateHost.equalsIgnoreCase(requestHost);
    } catch (Exception ex) {
      return false;
    }
  }

  @AuraEnabled
  public static String singleLicenseJWTSigner(
    String userId,
    String contactId,
    String licenseId
  ) {
    return CustomJWTSigner.singleLicenseJWTSigner(userId, contactId, licenseId);
  }
}
