module Constraints
  # Routes a request to the tenant app when its subdomain looks like an org
  # slug. Resolving it to a real Account happens in TenantScoped.
  class SubdomainConstraint
    def self.matches?(request)
      subdomain = request.subdomain
      subdomain.present? && !Account::RESERVED_SUBDOMAINS.include?(subdomain)
    end
  end
end
