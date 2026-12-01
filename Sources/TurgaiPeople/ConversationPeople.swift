public import TurgaiConversations

extension Person {
    /// `user`, as a conversation knows them.
    public init(_ user: UserID) {
        self.init(user.key, isGuest: user.isGuest)
    }
}

extension UserID {
    /// The person `person`, one of a conversation's people, is: refused when it names none.
    public init(_ person: Person) throws(UserIDError) {
        try self.init(key: person.id)
    }
}
