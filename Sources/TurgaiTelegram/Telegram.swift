#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

public struct TelegramUser: Codable, Equatable, Sendable {
    public let id: Int64
    public let isBot: Bool
    public let firstName: String
    public let lastName: String?
    public let username: String?

    public init(
        id: Int64,
        isBot: Bool = false,
        firstName: String = "",
        lastName: String? = nil,
        username: String? = nil
    ) {
        self.id = id
        self.isBot = isBot
        self.firstName = firstName
        self.lastName = lastName
        self.username = username
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case isBot = "is_bot"
        case firstName = "first_name"
        case lastName = "last_name"
        case username
    }
}

public struct TelegramChat: Codable, Equatable, Sendable {
    public let id: Int64
    public let type: String
    public let title: String?
    public let username: String?

    public init(
        id: Int64,
        type: String = "private",
        title: String? = nil,
        username: String? = nil
    ) {
        self.id = id
        self.type = type
        self.title = title
        self.username = username
    }
}

public struct TelegramPhotoSize: Codable, Equatable, Sendable {
    public let fileID: String
    public let fileUniqueID: String
    public let width: Int
    public let height: Int
    public let fileSize: Int64?

    public init(
        fileID: String,
        fileUniqueID: String,
        width: Int,
        height: Int,
        fileSize: Int64? = nil
    ) {
        self.fileID = fileID
        self.fileUniqueID = fileUniqueID
        self.width = width
        self.height = height
        self.fileSize = fileSize
    }

    private enum CodingKeys: String, CodingKey {
        case fileID = "file_id"
        case fileUniqueID = "file_unique_id"
        case width
        case height
        case fileSize = "file_size"
    }
}

public struct TelegramDocument: Codable, Equatable, Sendable {
    public let fileID: String
    public let fileUniqueID: String
    public let filename: String?
    public let mimeType: String?
    public let fileSize: Int64?

    public init(
        fileID: String,
        fileUniqueID: String,
        filename: String? = nil,
        mimeType: String? = nil,
        fileSize: Int64? = nil
    ) {
        self.fileID = fileID
        self.fileUniqueID = fileUniqueID
        self.filename = filename
        self.mimeType = mimeType
        self.fileSize = fileSize
    }

    private enum CodingKeys: String, CodingKey {
        case fileID = "file_id"
        case fileUniqueID = "file_unique_id"
        case filename = "file_name"
        case mimeType = "mime_type"
        case fileSize = "file_size"
    }
}

/// A part of a message's text Telegram marks, such as a mention: by username, or of someone with
/// none, who it names.
public struct TelegramEntity: Codable, Equatable, Sendable {
    public let type: String
    /// Where it starts, and how long it is, in UTF-16 code units, as Telegram counts them.
    public let offset: Int
    public let length: Int
    /// Who a `text_mention` names.
    public let user: TelegramUser?

    public init(type: String, offset: Int, length: Int, user: TelegramUser? = nil) {
        self.type = type
        self.offset = offset
        self.length = length
        self.user = user
    }
}

/// The message another replies to, as far as who wrote it.
public struct TelegramRepliedMessage: Codable, Equatable, Sendable {
    public let messageID: Int64
    public let from: TelegramUser?

    public init(messageID: Int64, from: TelegramUser?) {
        self.messageID = messageID
        self.from = from
    }

    private enum CodingKeys: String, CodingKey {
        case messageID = "message_id"
        case from
    }
}

public struct TelegramMessage: Codable, Equatable, Sendable {
    public let messageID: Int64
    public let from: TelegramUser?
    public let chat: TelegramChat
    public let date: Int64
    public let text: String?
    public let caption: String?
    public let photo: [TelegramPhotoSize]?
    public let document: TelegramDocument?
    /// What its text marks, such as mentions.
    public let entities: [TelegramEntity]?
    /// What its caption marks, when it has a caption instead of text.
    public let captionEntities: [TelegramEntity]?
    /// The message it replies to.
    public let replyToMessage: TelegramRepliedMessage?

    public init(
        messageID: Int64,
        from: TelegramUser?,
        chat: TelegramChat,
        date: Int64,
        text: String?,
        caption: String? = nil,
        photo: [TelegramPhotoSize]? = nil,
        document: TelegramDocument? = nil,
        entities: [TelegramEntity]? = nil,
        captionEntities: [TelegramEntity]? = nil,
        replyToMessage: TelegramRepliedMessage? = nil
    ) {
        self.messageID = messageID
        self.from = from
        self.chat = chat
        self.date = date
        self.text = text
        self.caption = caption
        self.photo = photo
        self.document = document
        self.entities = entities
        self.captionEntities = captionEntities
        self.replyToMessage = replyToMessage
    }

    private enum CodingKeys: String, CodingKey {
        case messageID = "message_id"
        case from
        case chat
        case date
        case text
        case caption
        case photo
        case document
        case entities
        case captionEntities = "caption_entities"
        case replyToMessage = "reply_to_message"
    }
}

public struct TelegramCallbackQuery: Codable, Equatable, Sendable {
    public let id: String
    public let from: TelegramUser
    public let message: TelegramMessage?
    public let data: String?

    public init(
        id: String,
        from: TelegramUser,
        message: TelegramMessage? = nil,
        data: String? = nil
    ) {
        self.id = id
        self.from = from
        self.message = message
        self.data = data
    }
}

public struct TelegramUpdate: Codable, Equatable, Sendable {
    public let updateID: Int64
    public let message: TelegramMessage?
    public let callbackQuery: TelegramCallbackQuery?

    public init(
        updateID: Int64,
        message: TelegramMessage? = nil,
        callbackQuery: TelegramCallbackQuery? = nil
    ) {
        self.updateID = updateID
        self.message = message
        self.callbackQuery = callbackQuery
    }

    private enum CodingKeys: String, CodingKey {
        case updateID = "update_id"
        case message
        case callbackQuery = "callback_query"
    }
}
