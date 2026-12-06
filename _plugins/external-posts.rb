require 'cgi'
require 'feedjira'
require 'httparty'
require 'jekyll'

module ExternalPosts
  class ExternalPostsGenerator < Jekyll::Generator
    safe true
    priority :high

    def generate(site)
      if site.config['external_sources'] != nil
        site.config['external_sources'].each do |src|
          p "Fetching external posts from #{src['name']}:"
          xml = HTTParty.get(src['rss_url']).body
          feed = Feedjira.parse(xml)
          feed.entries.each do |e|
            p "...fetching #{e.url}"
            slug = e.title.downcase.strip.gsub(' ', '-').gsub(/[^\w-]/, '')
            path = site.in_source_dir("_posts/#{slug}.md")
            doc = Jekyll::Document.new(
              path, { :site => site, :collection => site.collections['posts'] }
            )
            doc.data['external_source'] = src['name'];
            doc.data['feed_content'] = e.content;
            doc.data['title'] = "#{e.title}";
            doc.data['description'] = e.summary;
            doc.data['date'] = e.published;
            doc.data['redirect'] = e.url;
            site.collections['posts'].docs << doc

            add_creative_card(site, src, e, slug)
          end
        end
      end
    end

    # Also publish the article in Creative Space as a "Blog" post with its own
    # page (/creative/<slug>/), using the full text from the feed. The page links
    # back to the original and marks it as the canonical copy for search engines.
    def add_creative_card(site, src, entry, slug)
      creative = site.collections['creative']
      return if creative.nil?

      original = entry.url.to_s.split('?').first
      body = (entry.content || entry.summary).to_s
      body = body.gsub(%r{<img[^>]*src="https://medium\.com/_/stat[^"]*"[^>]*>}, '') # tracking pixel
      first_img = body[/<img[^>]*src="([^"]+)"/, 1]

      doc = Jekyll::Document.new(
        site.in_source_dir("_creative/#{slug}.md"), { :site => site, :collection => creative }
      )
      doc.data['layout'] = 'creative'
      doc.data['title'] = entry.title.to_s
      doc.data['category'] = 'blogs'
      doc.data['date'] = entry.published
      doc.data['description'] = summarize(entry.summary || body)
      doc.data['img'] = first_img if first_img
      doc.data['external_source'] = src['name']
      doc.data['external_url'] = original
      doc.data['canonical_url'] = original
      doc.content = body
      creative.docs << doc
    end

    # Plain-text teaser from the article's opening sentences (about 180 characters).
    def summarize(html, limit = 180)
      return nil if html.nil?
      text = html.gsub(/<figure.*?<\/figure>/m, ' ').gsub(/<[^>]+>/, ' ')
      text = CGI.unescapeHTML(text).gsub(/\s+/, ' ').strip
      return text if text.length <= limit
      sentences = text.split(/(?<=[.!?])\s+/)
      teaser = ''
      sentences.each do |s|
        break if (teaser + ' ' + s).strip.length > limit
        teaser = (teaser + ' ' + s).strip
      end
      teaser.empty? ? text[0, limit].sub(/\s+\S*\z/, '') + '…' : teaser
    end
  end

end
