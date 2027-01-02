# frozen_string_literal: true

# Keeps an AI agent's production runner from reading encrypted attributes: sign-in codes,
# webhook secrets and whatever you encrypt next. bin/production names the agent.
module AgentRunner
  class Blocked < StandardError; end

  # Console1984 normally returns ciphertext. Agents must not print that either.
  class NoDecryption < ActiveRecord::Encryption::EncryptingOnlyEncryptor
    def decrypt(...)
      raise Blocked, "Agents cannot read encrypted attributes"
    end
  end

  def self.install!(operator:)
    return unless ["Codex", "Claude Code"].include?(operator) || operator.start_with?("agent:")

    # The runner hook ends before the script starts. Protect the whole one-off process.
    context = ActiveRecord::Encryption.default_context
    context.encryptor = NoDecryption.new
    context.frozen_encryption = true
  end
end
