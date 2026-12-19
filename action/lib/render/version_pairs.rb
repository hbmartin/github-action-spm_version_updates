# frozen_string_literal: true

require_relative "markdown"

module Render
  # Keep source labels beside distinct version pairs within a package row.
  module VersionPairs
    def self.associate_sources(updates)
      pairs = updates.map { |update| update.except(:source) }
        .uniq
      pairs.one? ? pairs : updates.uniq
    end

    def self.version(value)
      Markdown.inline_code(Markdown.display_version(value))
    end

    def self.markdown(updates)
      updates.map { |update| pair(update) }
        .join("<br>")
    end

    def self.pair(update)
      current, available, source, note = update.values_at(:current, :available, :source, :note)
      summary = "#{version(current)} → #{version(available)}"
      summary = "#{summary} (#{Markdown.inline_code(source)})" if source
      note.to_s.strip.empty? ? summary : "#{summary}<br><sub>#{Markdown.table_cell(note)}</sub>"
    end
  end
end
