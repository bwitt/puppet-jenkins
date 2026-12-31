# frozen_string_literal: true

require 'spec_helper_acceptance'

# Exercises the authenticated CLI code paths: the native types (via
# jenkins::cli::config) and the jenkins::cli based defines (via the jenkins
# class cli_* params) against a jenkins with security enabled.
describe 'jenkins with security enabled', order: :defined do
  cli = 'java -jar /usr/share/java/jenkins-cli.jar -http -s http://localhost:8080'

  let(:security) do
    lambda do |model|
      <<~PUPPET
        class { 'jenkins':
          cli_username => 'admin',
          cli_password => 'hunter2',
        }

        class { 'jenkins::cli::config':
          cli_username => 'admin',
          cli_password => 'hunter2',
        }

        # jenkins_user requires mailer and sshd
        jenkins::plugin { [
          'display-url-api',
          'jakarta-activation-api',
          'jakarta-mail-api',
          'mailer',
          'mina-sshd-api-common',
          'mina-sshd-api-core',
          'sshd',
        ]: }

        # bcrypt hash of 'hunter2'
        jenkins_user { 'admin':
          ensure        => 'present',
          email_address => 'admin@example.org',
          full_name     => 'admin',
          password      => '#jbcrypt:$2a$10$QiROEodyzg1oqvxYGGZPUuC01WIUjeb5LJB84hhTjRJTCcYHg95JS',
        }

        class { 'jenkins::security':
          security_model => '#{model}',
        }

        Jenkins_user['admin'] -> Class['jenkins::security']
      PUPPET
    end
  end

  context 'enable security' do
    it_behaves_like 'an idempotent resource' do
      let(:manifest) { security.call('full_control') }
    end

    # anonymous read is allowed by default, the helper needs administer
    describe command("echo 'println 1' | #{cli} groovy =") do
      its(:exit_status) { is_expected.not_to eq 0 }
      its(:stderr) { is_expected.to match %r{anonymous is missing the Overall/Administer permission} }
    end

    describe command("#{cli} -auth admin:hunter2 who-am-i") do
      its(:exit_status) { is_expected.to eq 0 }
      its(:stdout) { is_expected.to match %r{Authenticated as: admin} }
    end
  end

  context 'native types' do
    it_behaves_like 'an idempotent resource' do
      let(:manifest) do
        <<~PUPPET
          #{security.call('full_control')}

          jenkins_slaveagent_port { '44445':
            ensure => 'present',
          }
        PUPPET
      end
    end

    describe file('/var/lib/jenkins/config.xml') do
      it { is_expected.to contain '<slaveAgentPort>44445</slaveAgentPort>' }
    end
  end

  context 'jenkins::cli based defines' do
    it_behaves_like 'an idempotent resource' do
      let(:manifest) do
        <<~PUPPET
          #{security.call('full_control')}

          jenkins::cli::exec { 'set_num_executors':
            command => ['set_num_executors', 5],
            unless  => '[ $($HELPER_CMD get_num_executors) -eq 5 ]',
          }
        PUPPET
      end
    end

    describe file('/var/lib/jenkins/config.xml') do
      it { is_expected.to contain '<numExecutors>5</numExecutors>' }
    end
  end

  # leave jenkins unsecured for the specs that follow
  context 'disable security' do
    it_behaves_like 'an idempotent resource' do
      let(:manifest) { security.call('unsecured') }
    end

    describe command("echo 'println 1' | #{cli} groovy =") do
      its(:exit_status) { is_expected.to eq 0 }
    end
  end
end
