# frozen_string_literal: true

module IngredientParser
  module En
    module FoundationFoods
      # Iteration order of CPython 3.14 sets of str or int, with PYTHONHASHSEED=0
      # (SipHash-1-3 with a zero key), the hash seed the golden files are made with.
      # Python sums float32 values in this order, so it decides their last bits.
      class PythonSet
        MASK64 = 0xFFFF_FFFF_FFFF_FFFF
        MINSIZE = 8
        LINEAR_PROBES = 9
        PERTURB_SHIFT = 5
        STR_HASH_CACHE_SIZE = 100_000

        @str_hashes = {}
        @str_hashes_mutex = Mutex.new

        class << self
          # Python's set(a) | set(b), as an Array in iteration order.
          def union(a, b)
            result = new
            result.merge(from(a))
            result.merge(from(b))
            result.to_a
          end

          def from(items)
            set = new
            items.each { |item| set.add(item) }
            set
          end

          def hash_of(item)
            case item
            when Integer then int_hash(item)
            when String then str_hash(item)
            else raise TypeError, "unsupported set element #{item.class}"
            end
          end

          def int_hash(value)
            modulus = (1 << 61) - 1
            hash = value.abs % modulus
            hash = -hash if value.negative?
            (hash == -1) ? -2 : hash
          end

          def str_hash(text)
            cached = @str_hashes_mutex.synchronize { @str_hashes[text] }
            return cached if cached

            hash = uncached_str_hash(text)
            @str_hashes_mutex.synchronize do
              @str_hashes.clear if @str_hashes.size >= STR_HASH_CACHE_SIZE
              @str_hashes[text] = hash
            end
          end

          private

          def uncached_str_hash(text)
            return 0 if text.empty?

            hash = siphash13(unicode_data(text))
            hash -= 1 << 64 if hash >= (1 << 63)
            (hash == -1) ? -2 : hash
          end

          def unicode_data(text)
            max = text.each_codepoint.max
            if max < 0x100
              text.encode(Encoding::ISO_8859_1).b
            elsif max < 0x10000
              text.encode(Encoding::UTF_16LE).b
            else
              text.encode(Encoding::UTF_32LE).b
            end
          end

          def siphash13(data)
            v0 = 0x736f6d6570736575
            v1 = 0x646f72616e646f6d
            v2 = 0x6c7967656e657261
            v3 = 0x7465646279746573
            size = data.bytesize
            full = size - (size % 8)
            data.byteslice(0, full).unpack("Q<*").each do |m|
              v3 ^= m
              v0, v1, v2, v3 = sip_round(v0, v1, v2, v3)
              v0 ^= m
            end
            tail = data.byteslice(full, size - full).bytes.each_with_index.sum { |byte, i| byte << (8 * i) }
            b = ((size << 56) & MASK64) | tail
            v3 ^= b
            v0, v1, v2, v3 = sip_round(v0, v1, v2, v3)
            v0 ^= b
            v2 ^= 0xff
            3.times { v0, v1, v2, v3 = sip_round(v0, v1, v2, v3) }
            (v0 ^ v1) ^ (v2 ^ v3)
          end

          def sip_round(v0, v1, v2, v3)
            v0 = (v0 + v1) & MASK64
            v2 = (v2 + v3) & MASK64
            v1 = rotate(v1, 13) ^ v0
            v3 = rotate(v3, 16) ^ v2
            v0 = rotate(v0, 32)
            v2 = (v2 + v1) & MASK64
            v0 = (v0 + v3) & MASK64
            v1 = rotate(v1, 17) ^ v2
            v3 = rotate(v3, 21) ^ v0
            v2 = rotate(v2, 32)
            [v0, v1, v2, v3]
          end

          def rotate(value, bits) = ((value << bits) | (value >> (64 - bits))) & MASK64
        end

        attr_reader :used

        def initialize
          @mask = MINSIZE - 1
          @keys = Array.new(MINSIZE)
          @hashes = Array.new(MINSIZE)
          @fill = 0
          @used = 0
        end

        def to_a = @keys.compact

        def add(key, hash = self.class.hash_of(key))
          i = hash & @mask
          perturb = hash & MASK64
          loop do
            slot = i
            last = i + ((i + LINEAR_PROBES <= @mask) ? LINEAR_PROBES : 0)
            while slot <= last
              if @keys[slot].nil?
                @keys[slot] = key
                @hashes[slot] = hash
                @fill += 1
                @used += 1
                resize((@used > 50_000) ? @used * 2 : @used * 4) if @fill * 5 >= @mask * 3
                return
              end
              return if @hashes[slot] == hash && @keys[slot] == key

              slot += 1
            end
            perturb >>= PERTURB_SHIFT
            i = (i * 5 + 1 + perturb) & @mask
          end
        end

        # CPython set_merge_lock_held.
        def merge(other)
          return if other.used.zero?

          resize((@used + other.used) * 2) if (@fill + other.used) * 5 >= @mask * 3
          if @fill.zero?
            if @mask == other.mask
              @keys = other.keys.dup
              @hashes = other.hashes.dup
            else
              other.each_entry { |key, hash| insert_clean(key, hash) }
            end
            @fill = @used = other.used
          else
            other.each_entry { |key, hash| add(key, hash) }
          end
        end

        protected

        attr_reader :mask, :keys, :hashes

        def each_entry
          @keys.each_with_index { |key, slot| yield key, @hashes[slot] unless key.nil? }
        end

        private

        def resize(minused)
          size = MINSIZE
          size <<= 1 while size <= minused
          return if size == MINSIZE && @mask == MINSIZE - 1

          old = []
          each_entry { |key, hash| old << [key, hash] }
          @mask = size - 1
          @keys = Array.new(size)
          @hashes = Array.new(size)
          old.each { |key, hash| insert_clean(key, hash) }
        end

        def insert_clean(key, hash)
          i = hash & @mask
          perturb = hash & MASK64
          loop do
            slot = i
            last = i + ((i + LINEAR_PROBES <= @mask) ? LINEAR_PROBES : 0)
            while slot <= last
              if @keys[slot].nil?
                @keys[slot] = key
                @hashes[slot] = hash
                return
              end
              slot += 1
            end
            perturb >>= PERTURB_SHIFT
            i = (i * 5 + 1 + perturb) & @mask
          end
        end
      end
    end
  end
end
