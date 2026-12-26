# frozen_string_literal: true

require_relative "../spec_helper"

sendable_superuser_passwords = {
  "ASCII special characters" => "Dummy1!/@%+ :?#&=password",
  "a literal percent-encoded sequence" => "Dummy1%21password",
  "non-ASCII characters" => "Dummy1pässwörd€",
}

unsendable_superuser_passwords = {
  "contains a line feed" => "Dummy1\npassword",
  "contains a carriage return" => "Dummy1\rpassword",
  "contains a null byte" => "Dummy1\0password",
  "contains a tab" => "Dummy1\tpassword",
  "contains a delete character" => "Dummy1\x7Fpassword",
  "ends with a line feed" => "Dummy1password\n",
  "starts with a space" => " Dummy1password",
  "ends with a space" => "Dummy1password ",
}

%w[psql pg_dump].each do |cmd|
  RSpec.describe Clover, "cli pg #{cmd}" do
    before do
      expect(Config).to receive(:postgres_service_project_id).and_return(@project.id).at_least(:once)
      @pg = Prog::Postgres::PostgresResourceNexus.assemble(
        project_id: @project.id,
        location_id: Location::HETZNER_FSN1_ID,
        name: "test-pg",
        target_vm_size: "standard-2",
        target_storage_size_gib: 64,
      ).subject
      @ref = [@pg.display_location, @pg.name].join("/")
      @conn_string = URI("postgres://postgres:#{@pg.superuser_password}@test-pg.#{@pg.ubid}.pg.example.com:5432/postgres?channel_binding=require")
      allow(Config).to receive(:postgres_service_hostname_v3).and_return("pg.example.com").at_least(:once)
      DnsZone.create(project_id: @project.id, name: "pg.example.com")
    end

    it "errors if client version is not 1.1.0+" do
      msg = "! Using the pg #{cmd} subcommand with your current ubi program is disallowed for security reasons. Please update your ubi program to version 1.1.0+."
      expect(cli(["pg", @ref, cmd], status: 400, env: {})).to start_with(msg)
      expect(cli(["pg", @ref, cmd], status: 400, env: {"HTTP_X_UBI_VERSION" => "1.0.0"})).to start_with(msg)
    end

    it "connects to database via #{cmd}" do
      expect(cli_exec(["pg", @ref, cmd], env: {"HTTP_X_UBI_VERSION" => "1.1.0"}, command_pgpassword: @pg.superuser_password)).to eq %W[#{cmd} -- postgres://postgres@test-pg.#{@pg.ubid}.pg.example.com:5432/postgres?sslmode=require&channel_binding=require]
    end

    it "supports #{cmd} options" do
      expect(cli_exec(["pg", @ref, cmd, "-a"], env: {"HTTP_X_UBI_VERSION" => "1.1.0"}, command_pgpassword: @pg.superuser_password)).to eq %W[#{cmd} -a -- postgres://postgres@test-pg.#{@pg.ubid}.pg.example.com:5432/postgres?sslmode=require&channel_binding=require]
    end

    sendable_superuser_passwords.each do |description, superuser_password|
      it "sends the unencoded password if it contains #{description}" do
        @pg.update(superuser_password:)
        expect(cli_exec(["pg", @ref, cmd], env: {"HTTP_X_UBI_VERSION" => "1.1.0"}, command_pgpassword: superuser_password)).to eq %W[#{cmd} -- postgres://postgres@test-pg.#{@pg.ubid}.pg.example.com:5432/postgres?sslmode=require&channel_binding=require]
      end
    end

    unsendable_superuser_passwords.each do |description, superuser_password|
      it "errors without sending the password if it #{description}" do
        @pg.update(superuser_password:)
        expect(cli(["pg", @ref, cmd], status: 400, env: {"HTTP_X_UBI_VERSION" => "1.1.0"})).to start_with("! Unable to pass the superuser password to #{cmd}, because it contains control characters, or starts or ends with a space.")
        expect(last_response.headers.keys).not_to include("ubi-pgpassword", "ubi-command-execute")
      end
    end

    it "supports -U option if the superuser password cannot be sent" do
      @pg.update(superuser_password: "Dummy1\npassword")
      expect(cli_exec(["pg", @ref, "-Upostgres", cmd], env: {"HTTP_X_UBI_VERSION" => "1.1.0"})).to eq %W[#{cmd} -- postgres://postgres@test-pg.#{@pg.ubid}.pg.example.com:5432/postgres?sslmode=require&channel_binding=require]
    end

    it "errors if client version is not 1.1.0+ and the superuser password cannot be sent" do
      @pg.update(superuser_password: "Dummy1\npassword")
      expect(cli(["pg", @ref, cmd], status: 400, env: {"HTTP_X_UBI_VERSION" => "1.0.0"})).to start_with("! Using the pg #{cmd} subcommand with your current ubi program is disallowed for security reasons.")
    end

    it "supports -U option for user name" do
      expect(cli_exec(["pg", @ref, "-Ufoo", cmd, "-a"])).to eq %W[#{cmd} -a -- postgres://foo@test-pg.#{@pg.ubid}.pg.example.com:5432/postgres?sslmode=require&channel_binding=require]
    end

    it "supports -d option for database name" do
      expect(cli_exec(["pg", @ref, "-dfoo", cmd, "-a"], env: {"HTTP_X_UBI_VERSION" => "1.1.0"}, command_pgpassword: @pg.superuser_password)).to eq %W[#{cmd} -a -- postgres://postgres@test-pg.#{@pg.ubid}.pg.example.com:5432/foo?sslmode=require&channel_binding=require]
    end
  end
end
